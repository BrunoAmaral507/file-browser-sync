# Security

[Português](SECURITY.md) · **English**

## Reporting a vulnerability

Please **do not open a public issue** for a security problem. Use GitHub's
private report instead: the repository's **Security** tab → **Report a
vulnerability**. Say what an attacker can do, and how to reproduce it.

You will get an answer as soon as possible. This is a small project with no
bug bounty.

## Supported versions

Only the latest release gets fixes. The apps offer every new version on their
own, from your server, so staying current is one tap.

## What is in scope

- The server (`server/`): the web UI, the API, sharing and public links, the
  sync tunnel.
- The desktop and Android apps (`apps/`).
- The Syncthing build (`patches/syncthing/`, `scripts/build-syncthing.sh`).
  A problem in Syncthing itself belongs to the
  [Syncthing project](https://syncthing.net/security/).

Running the server on the internet without HTTPS, or with the command runner
or open sign-up turned on, is a configuration choice and not a vulnerability.
The README explains how to put it on the internet safely.
