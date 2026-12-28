[English](SECURITY.en.md) | [简体中文](SECURITY.md)

# Security Policy

## Supported Versions

Security fixes are provided for the latest stable `1.x` release. Historical releases prior to `1.0.0` are no longer maintained. Before upgrading, review the [Changelog](CHANGELOG.en.md) and the [API Stability and Release Policy](Documentation/en/API_STABILITY.md).

## Reporting a Vulnerability

Do not disclose vulnerability details, credentials, user data, or exploit inputs in public issues. Use GitHub Security Advisories to submit a private report (reports in **English or Chinese** are both welcome):

<https://github.com/kmgcc/melismakit/security/advisories/new>

Please include as much of the following as possible:

- affected public module(s), platform(s), and a minimal reproduction input;
- release version or commit SHA;
- impact (crash, denial of service, out-of-bounds access, unbounded resource growth, information disclosure, etc.);
- any mitigations already tried, and a minimal suggested fix if available.

Strip credentials, account details, and private or unlicensed lyrics from logs, TTML files, and screenshots before attaching them.

## Response Process

Maintainers will acknowledge the report, assess scope and affected versions, and coordinate fixes and disclosure timelines within the private advisory. Fixes ship in a new release; published tags are never moved. Because MelismaKit is an independently maintained open-source project, response time depends on availability and complexity—there is no fixed SLA and no bug bounty program.

## Out of Scope

- Host application audio playback, music libraries, accounts, network scraping, and local permission handling;
- Vulnerabilities or data issues in third-party services;
- Issues affecting only unreleased development branches without a demonstrated impact on a released version;
- Generic automated scanner output without a minimal reproduction.

For licensing and third-party attribution, see [LICENSE](LICENSE) and [NOTICE](NOTICE).
