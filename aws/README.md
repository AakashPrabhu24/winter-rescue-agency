# Rescue Agency — AWS Serverless WebSocket Backend & WebGL Deployment

This directory contains the AWS Free-Tier serverless WebSocket backend, local Python 3.12 testing relay, and AWS Amplify hosting configuration for **Rescue Agency** (Godot 4.8 `GL Compatibility`, single-threaded WebGL).

---

## 1. Local WebSocket Relay (Immediate 2–4 Client Testing)

Run the zero-dependency Python 3.12 RFC 6455 relay locally on `ws://127.0.0.1:8765`:

```powershell
python aws/local_ws_test.py --host 127.0.0.1 --port 8765
```

Run the automated 2-client protocol verification suite (tests all 9 SPEC §3.4 actions, role slot enforcement, scoped `heli_state`, `mission_complete` leaderboard persistence, and disconnect host promotion):

```powershell
python aws/test_ws_relay.py
```

---

## 2. AWS SAM Serverless Stack (`aws/template.yaml` + `aws/lambda/handler.py`)

### Stack Resources (AWS Free-Tier Eligible)
- **`RescueAgencyConnections`** (`ConnectionsTable`): `PAY_PER_REQUEST`, `connectionId` PK, `RoomCodeIndex` GSI on `room_code`, TTL on `ttl`.
- **`RescueAgencyRooms`** (`RoomsTable`): `PAY_PER_REQUEST`, `roomCode` PK, TTL on `ttl`, optimistic `version` locking.
- **`RescueAgencyLeaderboard`** (`LeaderboardTable`): `PAY_PER_REQUEST`, `missionKey` PK + `completedAt` SK (records `wave`, `elapsedSec`, `reward`, `teamPlayers`).
- **`RescueAgencyWebSocketApi`** (`AWS::ApiGatewayV2::Api`): `WEBSOCKET`, `$request.body.action` routing, `prod` stage, `$connect` / `$disconnect` / `$default` routes.
- **`WebSocketHandlerFunction`**: Python 3.12 Lambda using built-in `boto3` (zero `pip` dependencies).

### Deploy Commands

Prerequisites: [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) and [AWS SAM CLI](https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/install-sam-cli.html) configured with `aws configure`.

```powershell
cd aws
sam build
sam deploy --guided
```

Suggested `--guided` answers:
- **Stack Name**: `rescue-agency-ws`
- **AWS Region**: e.g. `us-east-1`
- **Confirm changes before deploy**: `Y`
- **Allow SAM CLI IAM role creation**: `Y`
- **Save arguments to samconfig.toml**: `Y`

Copy the **`WebSocketWssUrl`** output (e.g. `wss://<api-id>.execute-api.us-east-1.amazonaws.com/prod`) and paste it into the **WebSocket URL** field in the Rescue Agency Multiplayer menu.

---

## 3. Godot 4.8 Single-Threaded WebGL Export (`export_presets.cfg`)

`export_presets.cfg` configures a single-threaded `Web` (`GL Compatibility`) build (`variant/thread_support=false`) with `exclude` filtering and downscaled/compressed textures (`assets/**/*.import`) so the browser `.pck` remains compact and compatible with standard HTTPS hosting without COOP/COEP headers.

### Export Templates Setup (Godot 4.8.stable)
Install Godot 4.8 Export Templates into:
```text
%APPDATA%\Godot\export_templates\4.8.stable\
```
Specifically ensure `web_nothreads_release.zip` (and `web_nothreads_debug.zip` / `web_release.zip` from the official `Godot_v4.8-stable_export_templates.tpz` archive) is extracted under `%APPDATA%\Godot\export_templates\4.8.stable\`.

In the Godot Editor: **Editor -> Manage Export Templates -> Download and Install**, or extract `Godot_v4.8-stable_export_templates.tpz` into `%APPDATA%\Godot\export_templates\4.8.stable\`.

### Export Command

```powershell
New-Item -ItemType Directory -Force -Path "build\web" | Out-Null
& "C:\Users\princ\Downloads\Godot_v4.8-stable_win64.exe(1)\Godot_v4.8-stable_win64_console.exe" --headless --path "C:\Users\princ\.gemini\antigravity\scratch\godot_menu_system" --import
& "C:\Users\princ\Downloads\Godot_v4.8-stable_win64.exe(1)\Godot_v4.8-stable_win64_console.exe" --headless --path "C:\Users\princ\.gemini\antigravity\scratch\godot_menu_system" --export-release "Web" "build/web/index.html"
```

---

## 4. AWS Amplify Hosting (`aws/amplify.yml`)

`aws/amplify.yml` serves `build/web/` with:
- `**/*.wasm`: `Content-Type: application/wasm`, `Cache-Control: public, max-age=31536000, immutable`
- `**/*.pck`: `Content-Type: application/octet-stream`, `Cache-Control: public, max-age=31536000, immutable`
- `**/*.js`: `Cache-Control: public, max-age=3600`
- `**/index.html`: `Cache-Control: no-cache, no-store, must-revalidate`

Because `variant/thread_support=false` is enabled in `export_presets.cfg`, `SharedArrayBuffer` / `Cross-Origin-Opener-Policy` / `Cross-Origin-Embedder-Policy` headers are **not** required.

To deploy via AWS Amplify Console:
1. Export `build/web/` locally (or add a build step in Amplify) and push/upload `build/web/` or connect the repository using `aws/amplify.yml` as the build spec (`AMPLIFY_MONOREPO_APP_ROOT` / build spec path).
2. Open the Amplify `https://...amplifyapp.com` URL in two browser tabs, paste your `wss://.../prod` WebSocket URL into **Multiplayer -> WebSocket URL**, and play!
