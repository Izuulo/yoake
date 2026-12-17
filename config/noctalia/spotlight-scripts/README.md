# Spotlight script commands

Every executable file here is a command in Spotlight (`$` lists them, and they answer plain search too), in
[Raycast's script-command format](https://github.com/raycast/script-commands): comments at the top give its title,
mode, icon and arguments. Scripts from that repository work as they are, as long as they don't need macOS.

| Comment | What it does |
|---|---|
| `@raycast.title` | the name (required) |
| `@raycast.mode` | `silent` (runs, the last line shows in the OSD), `compact` (a notification with the last line), `fullOutput` (Spotlight shows the output; Enter copies it) |
| `@raycast.icon` | an emoji |
| `@raycast.packageName` | the subtitle |
| `@raycast.argument1` … `3` | `{ "type": "text", "placeholder": "City", "optional": true }`: typed after the script's alias, or with Tab on its row |
| `@raycast.needsConfirmation` | `true`: Enter twice |
| `@raycast.currentDirectoryPath` | where it runs (else this folder) |

Give one an alias or a hotkey in Spotlight Settings → Commands. More folders: Settings → Advanced.
