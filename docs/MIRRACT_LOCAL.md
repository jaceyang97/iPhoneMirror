# Mirract Local

This branch is based on Mirract 1.8.5. The Windows app receives screen mirroring
over local AirPlay and sends pointer and keyboard input over Bluetooth HID.
The preview, device binding, local capture and recording use the upstream
implementations.

Use the bundled Original AirPlay receiver. Bluetooth control uses the iPhone's
AssistiveTouch settings. USB and Wi-Fi touch control can use an existing
developer authorization. The bridge will report when a compatible developer image
must be authorized or replaced, and will keep the current image in place.

The updater, online component and driver downloads, Apple ID IPA signing, Apple
developer image authorization, media URL handoff, and WHIP output are disabled.
IPA signing can still use a local certificate, the full intermediate certificate
chain, and local provisioning profiles. RTMP and SRT output require a literal
private IPv4 or loopback address. Screenshot, recording, and transfer options
retain their existing local destinations. Local settings are stored in the
current user's `%LOCALAPPDATA%\MirractLocal` directory.

Build from this branch with the project toolchain described in the
[upstream build guide](DEVELOPMENT.md). The Python bridge and driver tool must
come from the same checkout as the desktop application.
