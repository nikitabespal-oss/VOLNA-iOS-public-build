# API compatibility references

VOLNA contains an independent Swift client for the Yandex Music HTTP interfaces. Endpoint shapes, public protocol constants and signing interoperability were studied from [MarshalX/yandex-music-api](https://github.com/MarshalX/yandex-music-api), maintained by MarshalX and contributors. See the upstream [license](https://github.com/MarshalX/yandex-music-api/blob/main/LICENSE) and [documentation](https://ym.marshal.dev/).

The upstream Python package is not bundled or executed in the iOS app. The public protocol parameters in YandexAPI.swift are interoperability constants, not personal credentials or private VOLNA backend secrets. User OAuth tokens are held separately in the iOS Keychain.

Yandex Music and AirPlay are names belonging to their respective owners. VOLNA is an independent client. No affiliation is claimed. Demo audio and demo lyrics were created for this project; they are not third-party songs.

Radio-session and wave-setting wire formats and get-file-info signing are documented in the upstream SDK. The open-source desktop modification [rxzsu/YandexMusicMod](https://github.com/rxzsu/YandexMusicMod) was also inspected for protocol research. Its TypeScript code, UI, assets, response-patching implementation and analytics are not included. VOLNA implements the HTTP contracts independently in Swift; it does not fabricate a Plus subscription status.
