# Cellular setup on the Connection review branch

This experiment needs a saved iPhone pairing and LocalDevVPN. Keep Wi-Fi off and start with Cellular Data on. Neither method needs a personal VPN. Connecting leaves the preview in place. A route needs Start route and a one-time pin needs a separate Teleport confirmation. Keep LocalDevVPN available for Stop.

## One Apple Shortcut

1. Check that you can start LocalDevVPN. Pause other VPNs that automatically reconnect if they interfere.
2. In Apple Shortcuts, create a shortcut named **Elsepin Cellular Connect**. Use the guide in Settings → Connection → Cellular for the copy buttons.
3. Add **If**. Choose Shortcut Input as Text, condition **is**, and value `phase1`. Inside If, above Otherwise, add **Set Cellular Data** and select Off.
4. Add **URL** with `localdevvpn://enable?scheme=shortcuts`, then **Open URLs** with that URL. Add **Wait** for two seconds.
5. Between Otherwise and End If add **Set Cellular Data** and select On. Elsepin supplies `restore_cellular` to return data. Other inputs take the same safe branch. Do not add a disconnect or a personal VPN switch.
6. Save the shortcut, return to Elsepin and choose Connect over cellular. Review permission requests in the app that presents them.

The two old shortcuts and the optional VPN-switch recipe from earlier branches are superseded. The guide opens the Shortcuts editor. It does not install an automation. The Apple callback identifies the request. Only an independent service check can verify pairing. The data return checks for a usable cellular path. If a path is unavailable, check Settings → Cellular manually. An interrupted handoff leaves a reminder. Stop waiting ends only the wait.

## Airplane Mode

Open LocalDevVPN and start it, then return. Turning on Airplane Mode can end cellular calls. Keep Wi-Fi off. Acknowledge Airplane Mode in Elsepin for a short first check. Turn it off even if that check fails, make sure Cellular Data is on, then choose Finish setup. Elsepin checks the paired service again. It cannot directly read the Airplane Mode switch. If interrupted, restore service first.

The first successful probe can retain its authenticated connection on the serial command queue. A fresh check after service returns still gates the in-app pin confirmation. A stale confirmation or callback cannot move the phone. Unused handles expire. An admitted write is owned by the session and remains recoverable through Stop. If needed, reconnect LocalDevVPN manually and use Retry clear. A successful clear request can precede a fresh iPhone location.

## Validation

Run the two methods in `qa/cellular-review.txt` in the existing unsigned validation workflow. Simulator callbacks, network state, pairing and location commands use fixtures. On an iPhone verify the actual Shortcuts actions, radio transitions, helper response, fresh check and first explicit send, sustained route updates, interruption recovery and Stop. Treat a missing interface as undetected. Do not infer that the app is missing or that pairing failed. Check the actual Device IP in LocalDevVPN when using a custom endpoint.
