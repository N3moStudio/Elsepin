# Elsepin 2.7.1 · Build 128

## Install and check the connection

When signing the test IPA, keep ElsepinActivity, ElsepinShare and the same App Group on all three targets. In **Settings → Connection → Connection Doctor**, check which extensions are installed and whether Elsepin can open shared storage. Try one link and one shortcut to check the extensions' access after signing.

With no active session, opening the doctor checks the configured service once. It may retry once on a temporary failure. No location is sent or cleared by that check. A tunnel appearing in iOS does not prove the service is reachable. A green check during a session means the phone accepted an update. Other apps can take time to refresh.

After an interruption, review the last accepted update. Reconnecting a route leaves it paused. Press **Resume** when ready. If a clear is still unconfirmed, restore the connection and use **Retry clear**. Avoid starting a new trip until the previous one is resolved.

## Get a route into Elsepin

1. Share one place or directions from Apple Maps or Google Maps. Choose **Elsepin → Save for review**.
2. Open Elsepin on the same iPhone. Unlock the personal workspace and close any open editor. Review the link, leave it for later or discard it.
3. Check each place. If only a name was shared, choose the correct search result. For a shared place, preview a pin or choose a start and build a route. Apple Maps calculates the path. It can choose different streets.
4. The link supplies places. Build 128 does not import the original arrival time or traffic.
5. If the share action is missing, copy the link and use **Plan a route → Import from Maps**.

The extension saves a protected link on this phone without contacting the provider. The inbox accepts up to eight pending links and expires each after 24 hours. It removes expired files on the next inbox access. The inbox is excluded from backups. Reviewing a short link asks its map provider to expand it. Full links are parsed locally. Place searches and directions can contact Apple. Nothing starts from a share, reminder or widget tap.

## Plan the trip

- With two or more intermediate stops, tap **Reorder**. Drag a handle and apply the new order. Each stop keeps its wait and incoming movement settings. The start and destination stay fixed. Check the recalculated path before saving over a trip.
- Tap **Preview without changing location**. Scrub along the trip to check speed changes, bends and stops without sending updates.
- On a mapped drive, switch between **Road limits** and **Manual**. Manual keeps the target through later driving sections and interruptions until you switch back. In Road limits, a lower recorded limit caps the target. Where a limit is missing, set your own speed. The simulation still has a 90 mph ceiling and can slow for turns and stops.
- In **Library → Routes**, open the route menu and choose **Schedule reminder**. Set a date or use a quick time. The same menu edits or cancels it. iOS delivers a one-time alert without the route name. Tapping opens a readiness check and route preview. You must start the trip yourself. Focus, notification permissions and device settings can affect delivery.

## Try the Lock Screen

Add Elsepin to the iPhone Lock Screen and choose session details, a pin or a saved route. A route shortcut can preview its first pin or open the route for review. Names are optional. The Live Activity shows moving and paused progress and hides progress on stale updates. [Widget setup and privacy](WIDGETS-AND-AREAS.md) covers both types.

## What needs an iPhone

Check signer behavior, real sharing from both map apps, widget placement, lock and unlock, notification delivery, reconnecting on your network and clearing a held location. Simulator tests use synthetic routes and a simulated connection. See the [California comparison](CALIFORNIA-REVIEW.md) for the limits of the speed data.
