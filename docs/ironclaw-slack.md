# Slack events on the T14

Home Manager runs ironclaw-slack.service with a dedicated Caddy socket.
It accepts only POST /webhooks/extensions/slack/events and forwards the
original body and Slack headers to IronClaw for signature verification.
Keep ports 443 and 8443 private. Never point Funnel at port 3117 or the UI socket.

## Enroll once

After activating Home Manager, check the proxy locally. Expect 404 for the
root and 401 for an unsigned event. A 503 can indicate missing Slack setup.

```sh
socket=/run/user/1000/ironclaw-slack/events.sock
curl -i --unix-socket "$socket" http://localhost/
curl -i --unix-socket "$socket" -H 'Content-Type: application/json' -d '{}' http://localhost/webhooks/extensions/slack/events
```

Enable Funnel in the tailnet policy for this node. The Tailscale daemon
persists the mapping across reboots. Publishing a Unix socket requires
local sudo on this host, even for the Tailscale operator.

```sh
sudo tailscale funnel --bg --https=10000 unix:/run/user/1000/ironclaw-slack/events.sock
tailscale funnel status
```

Verify that only port 10000 is public. Configure the Slack deployment in
IronClaw Admin and connect the Slack extension. Disable Socket Mode,
enable Event Subscriptions and subscribe to the message.im bot event.
Use this Request URL for events and for the optional /ironclaw command.

```text
https://jwilger-t14.pintail-armadillo.ts.net:10000/webhooks/extensions/slack/events
```

Keep OAuth on the private browser origin at
https://jwilger-t14.pintail-armadillo.ts.net:8443/api/reborn/product-auth/oauth/slack/callback.
Confirm Slack verifies the URL, reinstall if requested, and send a new DM.

## Disable public access

Disable the mapping before removing the proxy. Leave both private routes intact.

```sh
sudo tailscale funnel --https=10000 off
tailscale funnel status
```
