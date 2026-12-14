# Data and limitations

Shift ships without a personal account, helper URL, helper key, pairing file,
signing identity, saved places, or an active deployment. Optional helpers belong
to each person who configures them.

## What stays on the device

Saved places, areas, routes, settings, recovery state, and edit history are local.
Optional app lock uses device authentication. Location-name privacy for the
Lock Screen and Dynamic Island does not hide information in other apps.

Library exports contain readable location data and supported preferences. They
exclude pairing secrets and helper credentials. Review where you save them.
Detailed developer logging is off by default in new installations; an existing
explicit recording preference is preserved. When enabled, the developer log may
include precise coordinates and user-entered notes;
review exports before sharing. It uses fixed 48-hour batches and a 256 MiB cap.
Expiry cleanup needs the app to execute; exported copies are outside its control.
No diagnostic log is automatically uploaded.

### Phone-only connection tests

Direct Wi-Fi checks the current iPhone’s own Wi-Fi address and stores the
selected interface name after successful verification. It does not search for
other phones. The optional Elsepin VPN extension configures one local IPv4 host
route, processes only the paired service's TCP packets and sets no DNS or
default route. It does not log packet contents. Its startup receipt contains
a random identifier. The separate one-minute signing test configures no routes.
Neither test sends a location change. Third-party apps can retain old readings.
See [testing your connection](PHONE-CONNECTIONS.md).

### Optional WireGuard profile on the development branch

On the first profile export Elsepin generates two local keys and keeps them
in a device-only Keychain item. The exported WireGuard configuration contains
the client private key. Files may sync an exported copy if you choose a cloud
destination. Save it under On My iPhone, import into WireGuard and delete the
export. Elsepin does not include these keys in its library backups.

The experimental helper listens only on the phone’s loopback address.
Its generated profile routes one local IPv4 address and supplies no DNS
configuration. The helper accepts the configured client and the developer
service only. You control the VPN in the WireGuard app.

## What connects to the network

Apple Maps services provide map tiles, search and directions. The developer
tunnel sends simulated-location commands to the paired iPhone. A configured
helper exchanges authorized location reports and comparison data with the app.
Running Shift is not a promise that all network activity stays on-device.

Cloud and Windows helpers are optional and unofficial. Their setup files are
access credentials. Keep them, Apple sign-in data, `.env` files and signing keys
out of GitHub. The cloud helper’s Apple login is lost on restart. The Windows
helper protects its persistent identity for its Windows user; a changed network
address or renewed credentials can require importing a new setup file.

## Emergency location

In an emergency, call your local emergency number immediately. In the U.S.,
call 911. Give your actual address or a nearby landmark if possible. Do not
wait to stop a simulation. See [the National 911 Program’s advice](https://www.911.gov/calling-911/).

[Apple describes emergency location sharing](https://www.apple.com/legal/privacy/data/en/safety-features/)
and says [location information may be used for an emergency call](https://support.apple.com/en-us/102515)
even when Location Services is disabled. These documents do not specify the
result of a call during a developer location simulation. Elsepin cannot tell
which location a dispatcher receives or guarantee the accuracy of that data.

The safety acknowledgment is stored locally. Library backup files do not
carry that acknowledgment, an active session timer, or the next check-in date.

## What confirmation means

The location service can accept a clear request before another app refreshes.
When location access is already authorized, Elsepin can request a fresh fix
after clearing. It checks the timestamp, accuracy and source flags. A fresh
sample still marked as simulated restores the warning and the option to retry.
An absent or ambiguous sample leaves the device reading unverified. The app
cannot inspect Google Maps or guarantee the physical location. Closing the app
before it receives the result can leave a pending clear for the next launch.

- A recent successful command is evidence that the location service accepted that command.
- A fresh matching Find My **Devices** report is separate evidence, limited to its timestamp and accuracy. It does not verify Find My People or every observer’s screen.
- An old report, an unavailable helper, or missing command evidence must not be treated as a fresh confirmation.
- iOS may suspend or terminate the app, delay notifications, and mark a Live Activity stale. There is no independent always-on push alarm.
- Closing the app is not the same as successfully clearing a simulated location.

Ordinary notification icons are system-controlled. Icon resources and native
alternate-icon selection do not guarantee that iOS refreshes a cached icon.
The test-banner feature introduced briefly in 2.4.3 is removed in 2.4.4.

Battery optimizations reduce unnecessary work, but no universal battery-life
improvement has been measured. Reliability comparisons show whole-phone battery
changes, not energy attributed exclusively to Shift.
