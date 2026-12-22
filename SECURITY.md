# Security Policy

## Supported versions

Only the latest stable release receives security updates.

## Reporting a vulnerability

Please report security vulnerabilities privately through [GitHub Security Advisories](https://github.com/ihormanzii/ace-ripple/security/advisories/new).

Include the affected version, reproduction steps and potential impact.

Please avoid disclosing vulnerabilities in public issues.

## Network security

- P2P streaming exposes your IP address to other peers.
- In 1.1.3 and later, the Outpace API listens only on `127.0.0.1:6878`. Earlier versions exposed it to the network.
- The TV relay on port `6888` lets anyone with network access watch or change the stream without authentication while the engine is running.
- Use Ace Ripple on trusted networks only.
- Avoid exposing these ports to the internet.
