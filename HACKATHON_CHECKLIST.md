# Hackathon submission checklist

The supplied tour rules were last updated December 16, 2026. Confirm the specific Winter Hacks opening and deadline on the event overview. The rules require work to begin after opening, a public repository, an under-three-minute YouTube demo, and a short writeup showing the problem, build and AWS use.

## Eligibility and history

- Each participant must independently meet the student, age, location and verification requirements. Confirm team size and registration.
- This repository contains earlier prototype and version commits. Compare the actual event opening with the original project start and commit history. If the project began before the event, the supplied rules say it does not qualify, even after a rewrite.
- Keep the real history intact. A license update does not change the project's start date.
- Resolve the unverified entries in [ASSET_LICENSES.md](ASSET_LICENSES.md) before submitting. Obtain the original license or replace the asset and rebuild both releases.

## Submission

- Submit once per team before the event deadline.
- Show the game and its AWS integration in a YouTube video under three minutes. Check the link while signed out.
- List all AI coding tools actually used. Codex and Antigravity were used during this project. The team should confirm the complete list and describe their own contributions.
- Include asset credits and license links. Review the [credits](CREDITS.txt) and [model inventory](licenses/model-audit.csv).
- Confirm AWS usage and costs with the account owner. Demonstrate the live multiplayer service and clearly distinguish Bedrock routing from the local fallback.

## Project writeup draft

Winter Rescue Agency is a cooperative alpine rescue game. A receptionist coordinates emergency calls while rescuers travel through a 3D world to reach survivors. The Godot client runs on Web and Windows.

The game uses a WebSocket connection to Amazon API Gateway. AWS Lambda handles room and game messages, DynamoDB stores room and connection state, and Amazon Bedrock can provide route planning. The client can fall back to local routing. AWS Amplify hosts the Web export. Windows players run the executable locally and connect to the same backend.

Add the team's actual event-time contributions, verification details and demo link before submission.
