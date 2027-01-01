# Elsepin Cellular Connect

Experimental local review after build 180. The installed build and its two old shortcuts do not implement this sequence. Do not delete either shortcut. The signed Locus shortcut has a different name, another app’s callback and a specific personal VPN. It cannot be used unchanged.

## Set up once for the review version

Start with an already paired iPhone, Cellular Data on, no active session or pending clear, and a previously working LocalDevVPN setup. In iPhone Settings → VPN → LocalDevVPN → Info, turn off Connect On Demand so it does not immediately reclaim the VPN slot after disconnecting. If you use a personal VPN, note the original settings first. Do not edit a managed VPN. Expect a short break in connectivity.

In Shortcuts, create **Elsepin Cellular Connect**. Use **Shortcut Input** as **Text**. Use a nested If / Otherwise chain so exactly one branch runs. Let Shortcuts finish normally to return through the callback that Elsepin supplies. No separate Open Elsepin action, location, pasteboard access, file, network request, profile download or personal data is needed.

| If input equals | Actions in order |
| --- | --- |
| `phase1` | If applicable, turn off On Demand for your usual VPN, then disconnect it. Set Cellular Data **off**. Open URLs with `localdevvpn://enable?scheme=shortcuts`. Wait **2 seconds**. Finish with data still off. |
| `restore_cellular` | Set Cellular Data **on**. Leave LocalDevVPN alone. |
| `restore_vpn` | Set Cellular Data **on** first. If applicable, turn off On Demand for your usual VPN. Disconnect LocalDevVPN. Open URLs with `localdevvpn://disable?scheme=shortcuts`. Wait **2 seconds**. Restore your usual VPN’s On Demand setting if it was previously on. |
| Otherwise, including empty input | Set Cellular Data **on** only. |

Without another VPN, skip every personal VPN action. No particular VPN name is assumed. This is a manual recipe. There is no signed Elsepin shortcut included. Use the matching version of the app. Start from **Settings → Connection → Connect over cellular** with LocalDevVPN selected.

## Check on the phone

1. First use **Connect over cellular** while idle with Wi-Fi off. This does not move the phone. Watch whether LocalDevVPN finishes connecting. Elsepin waits for the local interface, checks the paired service, asks for data back and checks the service again before showing **Connection verified**. If the service is temporarily unavailable it can restore data once for a retry. Keep the tunnel for continuous routes. Confirm Stop before **Return to my VPN**.
2. Separately, with no session pending, preview a pin on the map. **Teleport over cellular** requires confirmation. Elsepin asks for one pin only after a successful check. After acknowledgment it stops refreshing, asks for data and VPN restoration, and leaves Stop available. Acknowledgment does not establish how long iOS will retain the pin. If necessary reconnect LocalDevVPN before Stop or Retry clear. Verify both clearing and a fresh device location.
3. Cancel once before verification. Check for the data reminder and no movement. If interrupted, immediately check Settings → Cellular and turn Cellular Data on manually. Check VPN settings separately. The data-only action in Elsepin is an additional recovery option. A callback does not confirm the actual data switch or VPN state. Never retry a pending write by starting another session.
4. If it fails, record the app build, iOS, which action ran, whether data came back, iOS VPN status, LocalDevVPN status and Elsepin’s message from that same attempt. Include any permission prompt and issuing app. Omit coordinates, credentials, pairing files, profile names and logs.

## Scope

Reference [Locus v1.1.10 build 20](https://github.com/taney/Locus/blob/v1.1.10-b20/Locus/Engine/SmartConnectController.swift#L420-L473), [local interface](https://github.com/taney/Locus/blob/v1.1.10-b20/Locus/Support/LocalDevVPN.swift) and [Shortcut instructions](https://github.com/taney/Locus/blob/v1.1.10-b20/shortcuts/README.md). This implementation targets the local VPN path. It omits the remote OpenWrt branch, uses unique Elsepin callbacks, requires explicit pin confirmation and treats empty input as recovery. A known conflicting route cannot qualify. The readiness and transient retry windows are 12 seconds each. An in-flight native check retains its own timeout. Cancellations, changed selections and stale callbacks cannot authorize a new pin. The system can still complete a command already dispatched. Stop and recovery remain necessary.
