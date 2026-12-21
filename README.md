# Winter Rescue Agency

A cooperative 3D winter rescue game built with Godot 4.8. Players operate from a rescue agency headquarters, receive emergency calls, travel through an alpine world and bring survivors to safety.

## Project team

- [Princeviv2](https://github.com/Princeviv2)
- [Krishna-Singh-1](https://github.com/Krishna-Singh-1)
- [AarnavPrabhu21](https://github.com/AarnavPrabhu21)
- [AakashPrabhu24](https://github.com/AakashPrabhu24) — Project Manager and Release Lead. Coordinates integration, final QA, regression testing, release validation and GitHub version publishing.

See [Team contributions](TEAM_CONTRIBUTIONS.md) for the team-provided project roles.

GitHub's Contributors sidebar is generated from linked commits on the default branch. See [CONTRIBUTING.md](CONTRIBUTING.md) for attribution guidance.

## Play

- **Web:** Open the [hosted game](https://winter-rescue-agency.amplify.app/), or deploy the files in [build/web](build/web/).
- **Windows:** Download [windows/Windows Version.zip](windows/Windows%20Version.zip). Extract it and run `AWS-WINTER-AGENCY.exe` from the x64 folder. The archive also includes an x86 build, a README and asset credits.
- **Solo:** Select Solo Play, choose a character and start. Visit the HQ dispatch desk to review and accept calls.
- **Co-op:** Select Multiplayer, enter a name and create a room. Share the four-letter room code with teammates. They enter the same code and select Join Room. The host starts the shift. A room supports one receptionist and up to three rescuers.

Windows and Web clients can use the same WebSocket server and room code. Internet access is required for online play. If prompted for a server URL, use the same `wss://` endpoint on every client. The configured AWS endpoint is `wss://rcvc7fi4j0.execute-api.ap-southeast-2.amazonaws.com/prod`. Server availability depends on the AWS deployment.

## How the game works

The receptionist coordinates calls from the HQ dispatch desk. Rescuers follow mission prompts, travel by ground vehicle or helicopter, and use the equipment provided to help survivors. The mission system includes avalanche and bridge or river rescue scenarios. Players can explore the headquarters and surrounding roads, settlements and mountains.

Use WASD to move, the mouse to look, Shift to sprint, Ctrl to crouch and Space to jump. V changes the camera, M opens the map, and Esc or P opens pause. Follow the on-screen interaction prompts. How to Play in the main menu explains the current controls and mission flow.

## Architecture

Winter Rescue Agency is a cooperative disaster-response game. Godot renders the world on each player's device. AWS hosts the browser export and coordinates online sessions through a serverless WebSocket backend. Windows players run the executable locally and connect to the same backend.

![Winter Rescue Agency architecture](WinterRescue_Architecture_Static.png)

The diagram illustrates the service relationships. Its example region is `us-east-1`; the shared endpoint currently documented for this project is in `ap-southeast-2`. Deployments can use a different supported region.

| Service | How the project uses it |
| --- | --- |
| Godot | Runs the 3D game, controls, missions, UI and local route fallback. The Web export uses WebAssembly and WebGL. |
| AWS Amplify Hosting | Serves the pre-exported browser files in `build/web/` over HTTPS using `amplify.yml`. |
| Amazon API Gateway | Accepts WebSocket connections on the `prod` stage and routes JSON messages by action. |
| AWS Lambda | Runs the Python 3.12 handler for connections, rooms, role claims, game events, leaderboard updates and route requests. |
| Amazon DynamoDB | Stores connection records, rooms and leaderboard entries in three on-demand tables. |
| Amazon Bedrock | Lets the backend request route planning from the configured model, Amazon Nova Lite by default. The game can fall back to local routing when AI routing is unavailable. |
| AWS IAM | Controls the Lambda execution role's access to DynamoDB, Bedrock and API Gateway connection management. |
| AWS SAM | Defines and deploys the backend resources from `aws/template.yaml`. |
| CloudWatch | Provides Lambda logs for troubleshooting the deployed backend. |
| GitHub | Hosts the source, release files and project documentation. |

### AWS console services

![AWS console showing service shortcuts for Amplify, Bedrock, API Gateway, Lambda, IAM and DynamoDB](docs/images/aws-console-services.png)

The console screenshot shows service shortcuts. Check the deployed stack and its outputs to verify a particular environment.

## Repository layout

| Path | Contents |
| --- | --- |
| `project.godot`, `scenes/`, `scripts/`, `shaders/` | Godot project and game logic |
| `assets/`, `data/` | World, models, audio and mission data |
| `build/web/` | Ready-to-host Web export |
| `windows/` | Windows release archive and setup guide |
| `aws/` | SAM backend template, Lambda code and deployment helpers |
| `tests/` | Project checks and integration tests |
| `CREDITS.txt` | Asset attribution and license notes |

## Open the source project

Install Git, Git LFS and Godot 4.8. Clone the repository and fetch LFS assets before opening the project.

```powershell
git lfs install
git clone https://github.com/AakashPrabhu24/winter-rescue-agency.git
Set-Location winter-rescue-agency
git lfs pull
```

Open `project.godot` in Godot. Allow the initial asset import to finish, then run the main scene. For local multiplayer development, see `aws/local_ws_test.py` and the network settings in the game. The editor defaults to a local WebSocket server unless configured otherwise.

## Host the Web build

Deploy the contents of `build/web/` to an HTTPS static host. For Amplify Hosting, connect this repository and select the `main` branch. The root `amplify.yml` points the hosting build to the pre-exported files. Alternatively, create a ZIP containing the files inside `build/web/` and use Amplify's manual deployment flow.

To rebuild, install Godot 4.8 export templates and export the **Web** preset to `build/web/index.html`. Keep all generated files together. Serve WebAssembly with the `application/wasm` content type and refresh cached files when publishing a new build.

## Deploy or configure multiplayer

The backend infrastructure is defined in `aws/template.yaml`. Review the template, permissions, region and Bedrock model availability before deploying. AWS resources can incur charges. Use an authorized AWS identity with permissions to create the resources in the template.

```powershell
aws sts get-caller-identity
Set-Location aws
sam build
sam deploy --guided
```

Use the resulting WebSocket URL in the Multiplayer screen on each client. For Windows, `multiplayer.cfg` beside the executable supplies the default. The existing shared endpoint is hosted in `ap-southeast-2`. See [RELEASE_DEPLOYMENT.md](RELEASE_DEPLOYMENT.md) and [aws/DEPLOY_WINDOWS.md](aws/DEPLOY_WINDOWS.md) for deployment details.

## Troubleshooting

- **Game does not start:** Extract the entire Windows archive and keep the EXE and PCK together. For source builds, run `git lfs pull` and reimport in Godot.
- **Cannot join a room:** Check internet access, confirm both players use the same secure WebSocket URL and room code, and check API Gateway and Lambda logs if you administer the backend.
- **Web build fails to load:** Check that the generated files are served together over HTTPS and that the host serves WebAssembly correctly. Clear stale cached versions after a deployment.
- **AI route unavailable:** Local routing can continue when Bedrock is unavailable. Check Lambda logs and model permissions if you manage the backend.

## Credits

See [CREDITS.txt](CREDITS.txt) and [ASSET_LICENSES.md](ASSET_LICENSES.md) for attribution, license texts and unresolved asset sources.



