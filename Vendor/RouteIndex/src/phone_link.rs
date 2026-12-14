//! App-local WireGuard peer for the paired iPhone's development service.
//! No public listener, default route, network forwarding, DNS, or disk storage.
//! Only authenticated traffic between the two fixed profile addresses can be
//! returned to the same WireGuard client. The iPhone still requires RPPairing.
use boringtun::noise::errors::WireGuardError;
use boringtun::noise::{Packet, Tunn, TunnResult};
use boringtun::x25519::{PublicKey, StaticSecret};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::net::{Ipv4Addr, UdpSocket};
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicBool, Ordering},
};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

const LOCAL: Ipv4Addr = Ipv4Addr::LOCALHOST;
const PORT: u16 = 52183;
const SERVICE: u16 = 49152;
// Some stacks, including the WireGuard userspace test client, allocate
// ephemeral ports below 49152. Only the service endpoint has a fixed port.
const FIRST_CLIENT_PORT: u16 = 16000;
const PHONE: [u8; 4] = [10, 77, 42, 2];
const DEVICE: [u8; 4] = [10, 77, 42, 1];
const MTU: usize = 1280;
const CAP: usize = 2048;

#[derive(PartialEq, Eq, Hash)]
struct Profile {
    server: [u8; 32],
    client: [u8; 32],
}

impl Profile {
    // BoringTun reserves the low byte of the receiver index for its session
    // counter. A stable 24-bit peer label lets a restarted helper recognize
    // likely stale traffic. This is a routing hint only, never authentication.
    fn index(&self) -> u32 {
        let mut hash = DefaultHasher::new();
        self.hash(&mut hash);
        (hash.finish() & 0x00ff_ffff) as u32
    }
}

struct Worker {
    closed: Arc<AtomicBool>,
    thread: JoinHandle<()>,
    profile: Profile,
}
static ACTIVE: Mutex<Option<Worker>> = Mutex::new(None);

// Both directions belong to a single local connection. Reject fragments,
// options, other peers and other ports. Reversing only IP addresses preserves
// both IPv4 and TCP pseudo-header checksums (the sums are commutative).
fn local_only(packet: &mut [u8]) -> bool {
    if !(40..=MTU).contains(&packet.len())
        || packet[0] != 0x45
        || packet[9] != 6
        || u16::from_be_bytes([packet[2], packet[3]]) as usize != packet.len()
        || u16::from_be_bytes([packet[6], packet[7]]) & !0x4000 != 0
        || packet[12..16] != PHONE
        || packet[16..20] != DEVICE
        || !(5..=15).contains(&(packet[32] >> 4))
        || 20 + ((packet[32] >> 4) as usize) * 4 > packet.len()
    {
        return false;
    }
    let src = u16::from_be_bytes([packet[20], packet[21]]);
    let dst = u16::from_be_bytes([packet[22], packet[23]]);
    let client = match (src, dst) {
        (SERVICE, client) | (client, SERVICE) => client,
        _ => return false,
    };
    if client < FIRST_CLIENT_PORT || client == SERVICE {
        return false;
    }
    packet[12..16].copy_from_slice(&DEVICE);
    packet[16..20].copy_from_slice(&PHONE);
    true
}

fn stale_data(packet: &[u8], index: u32) -> bool {
    // Only consider transport data with room for an IPv4/TCP header.
    const OVERHEAD: usize = 32;
    (40 + OVERHEAD..=MTU + OVERHEAD).contains(&packet.len())
        && matches!(Tunn::parse_incoming_packet(packet),
            Ok(Packet::PacketData(data)) if data.receiver_idx >> 8 == index)
}

fn serve(socket: UdpSocket, mut peer: Tunn, index: u32, closed: Arc<AtomicBool>) {
    let mut input = [0u8; CAP];
    let mut output = [0u8; CAP];
    let mut response = [0u8; CAP];
    let mut timer = Instant::now();
    let mut timed = [0u8; CAP];
    while !closed.load(Ordering::Acquire) {
        let (size, from) = match socket.recv_from(&mut input) {
            Ok(v) => v,
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::Interrupted
                        | std::io::ErrorKind::WouldBlock
                        | std::io::ErrorKind::TimedOut
                        | std::io::ErrorKind::ConnectionReset
                        | std::io::ErrorKind::ConnectionRefused
                ) =>
            {
                continue;
            }
            Err(_) => break,
        };
        if closed.load(Ordering::Acquire) {
            break;
        }
        if size == 0 || size == CAP || from.ip() != LOCAL {
            continue;
        }
        // Drive expiry, rate limiting and rekeying on incoming traffic, with
        // no background polling. Only send timer output to a matching peer.
        let pending = if timer.elapsed() >= Duration::from_secs(1) {
            timer = Instant::now();
            match peer.update_timers(&mut timed) {
                TunnResult::WriteToNetwork(bytes) => Some(bytes),
                _ => None,
            }
        } else {
            None
        };
        match peer.decapsulate(Some(from.ip()), &input[..size], &mut output) {
            TunnResult::WriteToNetwork(bytes) => {
                let _ = socket.send_to(bytes, from);
            }
            TunnResult::WriteToTunnelV4(packet, _) => {
                if local_only(packet) {
                    if let Some(bytes) = pending {
                        let _ = socket.send_to(bytes, from);
                    }
                    if let TunnResult::WriteToNetwork(bytes) =
                        peer.encapsulate(packet, &mut response)
                    {
                        let _ = socket.send_to(bytes, from);
                    }
                }
            }
            // The VPN extension can outlive Elsepin. Drop its obsolete
            // ciphertext and request a fresh, authenticated key exchange.
            // Never send application data here. BoringTun suppresses duplicate
            // initiations and schedules retries at its normal rekey interval.
            TunnResult::Err(WireGuardError::NoCurrentSession)
                if from.port() >= FIRST_CLIENT_PORT
                    && from.port() != PORT
                    && stale_data(&input[..size], index)
                    && peer.time_since_last_handshake().is_none() =>
            {
                if let Some(bytes) = pending {
                    if matches!(
                        Tunn::parse_incoming_packet(bytes),
                        Ok(Packet::HandshakeInit(_))
                    ) {
                        let _ = socket.send_to(bytes, from);
                    }
                } else if let TunnResult::WriteToNetwork(bytes) =
                    peer.format_handshake_initiation(&mut response, false)
                {
                    let _ = socket.send_to(bytes, from);
                }
            }
            _ => {}
        }
    }
}

fn close(worker: Worker) {
    worker.closed.store(true, Ordering::Release);
    // Wake the blocking receive with an empty local datagram. The read timeout
    // also bounds teardown if the network stack is shutting down.
    if let Ok(waker) = UdpSocket::bind((LOCAL, 0)) {
        let _ = waker.send_to(&[], (LOCAL, PORT));
    }
    let _ = worker.thread.join();
}

fn activate(secret: [u8; 32], public: [u8; 32]) -> bool {
    let secret = StaticSecret::from(secret);
    let client = PublicKey::from(public);
    let profile = Profile {
        server: PublicKey::from(&secret).to_bytes(),
        client: public,
    };
    if profile.server == profile.client || !secret.diffie_hellman(&client).was_contributory() {
        return false;
    }
    let Ok(mut worker) = ACTIVE.lock() else {
        return false;
    };
    if worker
        .as_ref()
        .is_some_and(|w| w.profile == profile && !w.thread.is_finished())
    {
        return true;
    }
    if let Some(previous) = worker.take() {
        close(previous);
    }
    let Ok(socket) = UdpSocket::bind((LOCAL, PORT)) else {
        return false;
    };
    if socket
        .set_read_timeout(Some(Duration::from_secs(3)))
        .is_err()
    {
        return false;
    }
    let closed = Arc::new(AtomicBool::new(false));
    let token = closed.clone();
    let index = profile.index();
    let link = Tunn::new(secret, client, None, None, index, None);
    let Ok(thread) = thread::Builder::new()
        .name("elsepin-local-link".into())
        .spawn(move || serve(socket, link, index, token))
    else {
        return false;
    };
    *worker = Some(Worker {
        closed,
        thread,
        profile,
    });
    true
}

/// # Safety
/// Each non-null pointer must contain 32 readable bytes for this call only.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ep_phone_link_start(secret: *const u8, public: *const u8) -> i32 {
    if secret.is_null() || public.is_null() {
        return 0;
    }
    std::panic::catch_unwind(|| {
        let secret = unsafe { secret.cast::<[u8; 32]>().read() };
        let public = unsafe { public.cast::<[u8; 32]>().read() };
        if secret == [0; 32] || public == [0; 32] {
            return 0;
        }
        i32::from(activate(secret, public))
    })
    .unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "C" fn ep_phone_link_stop() {
    let _ = std::panic::catch_unwind(|| {
        if let Ok(mut active) = ACTIVE.lock() {
            if let Some(worker) = active.take() {
                close(worker);
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    fn example() -> [u8; 40] {
        let mut p = [0u8; 40];
        p[0] = 0x45;
        p[3] = 40;
        p[9] = 6;
        p[32] = 0x50;
        p[12..16].copy_from_slice(&PHONE);
        p[16..20].copy_from_slice(&DEVICE);
        p[20..22].copy_from_slice(&52100u16.to_be_bytes());
        p[22..24].copy_from_slice(&SERVICE.to_be_bytes());
        p
    }

    #[test]
    fn only_one_service_and_one_device() {
        let mut valid = example();
        assert!(local_only(&mut valid));
        assert_eq!(valid[12..16], DEVICE);
        assert_eq!(valid[16..20], PHONE);
        for port in [16000u16, 32768, 49151, 52100, 65535] {
            let mut packet = example();
            packet[20..22].copy_from_slice(&port.to_be_bytes());
            let mut reply = packet;
            reply[20..24].rotate_left(2);
            assert!(local_only(&mut packet));
            assert!(local_only(&mut reply));
        }
        for port in [0u16, 443, 15999, SERVICE] {
            let mut packet = example();
            packet[20..22].copy_from_slice(&port.to_be_bytes());
            assert!(!local_only(&mut packet));
        }
        let mut reverse = example();
        reverse[20..24].rotate_left(2);
        assert!(local_only(&mut reverse));
        for (i, v) in [
            (0, 0x46),
            (3, 41),
            (6, 0x20),
            (7, 1),
            (9, 17),
            (12, 0),
            (19, 3),
            (20, 0),
            (22, 0),
            (32, 0),
        ] {
            let mut wrong = example();
            wrong[i] = v;
            assert!(!local_only(&mut wrong));
        }
        for i in 0..40 {
            assert!(!local_only(&mut example()[..i]));
        }
    }

    #[test]
    fn only_matching_data_can_request_recovery() {
        let profile = Profile {
            server: [3; 32],
            client: [5; 32],
        };
        let mut packet = [0; MTU + 33];
        packet[..4].copy_from_slice(&4u32.to_le_bytes());
        let receiver = profile.index() << 8 | 17;
        packet[4..8].copy_from_slice(&receiver.to_le_bytes());
        for size in [72, 96, MTU + 32] {
            assert!(stale_data(&packet[..size], profile.index()));
            assert!(!stale_data(&packet[..size], profile.index() ^ 1));
        }
        for size in [0, 32, 71, MTU + 33] {
            assert!(!stale_data(&packet[..size], profile.index()));
        }
        packet[0] = 1;
        assert!(!stale_data(&packet[..148], profile.index()));
    }

    #[test]
    fn reject_invalid_keys() {
        let secret = [91; 32];
        let public = PublicKey::from(&StaticSecret::from(secret)).to_bytes();
        let null = std::ptr::null();
        let zero = [0; 32];
        let mut low_order = zero;
        low_order[0] = 1;
        for (sk, pk) in [
            (null, public.as_ptr()),
            (secret.as_ptr(), null),
            (zero.as_ptr(), public.as_ptr()),
            (secret.as_ptr(), zero.as_ptr()),
            (secret.as_ptr(), low_order.as_ptr()),
            (secret.as_ptr(), public.as_ptr()),
        ] {
            assert_eq!(unsafe { ep_phone_link_start(sk, pk) }, 0);
        }
    }

    #[test]
    fn own_client_handshake_delivery_and_shutdown() {
        let server = StaticSecret::from([47; 32]);
        let phone = StaticSecret::from([93; 32]);
        let allowed = PublicKey::from(&phone).to_bytes();
        let occupied = UdpSocket::bind((LOCAL, PORT)).unwrap();
        assert!(!activate(server.to_bytes(), allowed));
        drop(occupied);
        let socket = UdpSocket::bind((LOCAL, 0)).unwrap();
        socket.connect((LOCAL, PORT)).unwrap();
        socket
            .set_read_timeout(Some(Duration::from_secs(2)))
            .unwrap();
        assert!(activate(server.to_bytes(), allowed));
        assert!(activate(server.to_bytes(), allowed));
        let mut client = Tunn::new(phone, PublicKey::from(&server), None, None, 2, None);
        let mut input = [0u8; CAP];
        let mut out = [0u8; CAP];
        let TunnResult::WriteToNetwork(first) = client.encapsulate(&example(), &mut out) else {
            panic!()
        };
        socket.send(first).unwrap();
        let n = socket.recv(&mut input).unwrap();
        let TunnResult::WriteToNetwork(confirm) =
            client.decapsulate(Some(LOCAL.into()), &input[..n], &mut out)
        else {
            panic!()
        };
        socket.send(confirm).unwrap();
        let TunnResult::WriteToNetwork(data) = client.decapsulate(None, &[], &mut out) else {
            panic!()
        };
        socket.send(data).unwrap();
        let n = socket.recv(&mut input).unwrap();
        let TunnResult::WriteToTunnelV4(response, _) =
            client.decapsulate(Some(LOCAL.into()), &input[..n], &mut out)
        else {
            panic!()
        };
        let mut expected = example();
        assert!(local_only(&mut expected));
        assert_eq!(response, expected);
        let stranger = StaticSecret::from([112; 32]);
        let mut other = Tunn::new(stranger, PublicKey::from(&server), None, None, 3, None);
        socket
            .set_read_timeout(Some(Duration::from_millis(200)))
            .unwrap();
        let TunnResult::WriteToNetwork(untrusted) = other.encapsulate(&example(), &mut out) else {
            panic!()
        };
        socket.send(untrusted).unwrap();
        assert!(matches!(socket.recv(&mut input), Err(ref err) if matches!(
            err.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
        )));
        ep_phone_link_stop();
        ep_phone_link_stop();
        assert!(UdpSocket::bind((LOCAL, PORT)).is_ok());
    }
}
