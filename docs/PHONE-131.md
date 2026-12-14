# Checking LocalDevVPN on your iPhone

## Where to look

Open **Settings → Connection → Development tunnel**. Select LocalDevVPN.
The **VPN tunnel** row can show **Detected** before pairing. In **Connection
Doctor**, use the **Developer service** row to check for **Verified**.

1. Connect your iPhone to Wi-Fi and open LocalDevVPN. Start its tunnel.
2. Return to Elsepin. The VPN row should show **Detected**. A newer helper
   may assign `10.7.1.1` to the interface while routing the peer `10.7.0.1`.
   Leave the device target at `10.7.0.1` unless the helper gives a different peer.
3. Open **Advanced connection settings**. Paste the peer as
   `10.7.0.1/32`, tap **Save tunnel IP** and confirm that the field now
   reads `10.7.0.1`. Only change settings while idle.
4. Run **Check connection** with the correct pairing file. Confirm that the
   verified state appears only after a successful service check.
5. With no session running, disconnect the VPN and revisit the screen.
   The detection hint should clear. A different active VPN can also provide
   a route. Confirm the developer service before relying on the connection.

## Why it works

The previous check compared the VPN interface with the peer’s first three
address components. [Locus 1.0.3](https://github.com/ChrisMack32/Locus/commit/bd0c1c39509ddc76ffe2c295624df903132b556f)
showed why that missed updated LocalDevVPN configurations. The new check asks
the OS which source address it would use for the destination. It compares
that address with active VPN interfaces. The lookup sends no UDP payload.

When route selection returns no address, the older same-subnet check remains
available. An explicit route through another interface takes precedence.
The hint can neither start a trip nor verify what other apps see. WireGuard
and the experimental built-in provider retain their own address checks.
This change does not install a VPN or add any entitlement.

[Build 130 walkthrough](PHONE-130.md) · [Setup guide](../SETUP.md)
