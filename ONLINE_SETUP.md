# Online multiplayer setup

The app uses Nakama's relayed real-time match API for private friend matches. This is a networking scaffold, not a hosted production service.

## Required before online rooms can work

1. Deploy a public Nakama server with TLS/HTTPS. A server running only on a developer computer cannot be reached from two phones on separate networks.
2. Add the Nakama Godot 4 SDK from the official project: https://github.com/heroiclabs/nakama-godot
3. In Godot, add the SDK's Nakama.gd script as an Autoload named Nakama.
4. In scripts/online_manager.gd, set server_host to the public hostname, server_port to 443, server_scheme to https, and server_key to the key configured on your Nakama server.
5. Export and install the same game build on both phones. The host creates a room and shares the returned match ID; the other player enters it in the join field.

## Current online protocol

- Op code 1: controlled player's position.
- Op code 2: host-relayed world snapshot (ball, bot positions, score and match clock).
- Room creation and joining use Nakama relayed matches.

This relayed mode is intended for private friend play/testing. It is not server-authoritative and should not be used for ranked or competitive public matchmaking. The host currently simulates the ball and bot state.

Official guides:
- Godot SDK: https://heroiclabs.com/docs/nakama/client-libraries/godot/
- Real-time matches: https://heroiclabs.com/docs/nakama/client-libraries/godot/#matches
