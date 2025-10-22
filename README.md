# CertChain — Proof-of-Skill Credential Platform

A decentralized credential verification system built on Stacks blockchain that issues, manages, and verifies skill and education credentials as non-transferable NFTs.

## Overview

CertChain enables training providers, educational institutions, and certification bodies to issue tamper-proof digital credentials directly to learner wallets. Credentials are instantly verifiable by anyone via on-chain reads or QR code scans, eliminating manual verification processes and reducing credential fraud.

## Problem Statement

- **Manual Verification**: Recruiters and institutions spend days verifying credentials through manual processes
- **Credential Fraud**: Counterfeit certificates are difficult to detect and widespread
- **Fragmented Records**: Learners lack a unified, portable portfolio across multiple issuers
- **Time-Bound Skills**: No automated expiry/renewal system for certifications requiring periodic updates

## Solution

CertChain provides:

- **Tamper-Proof Credentials**: Blockchain-anchored certificates that cannot be forged
- **Instant Verification**: Sub-2-second verification via QR codes or on-chain queries
- **Portable Portfolios**: Aggregated multi-issuer credential view for learners
- **Smart Expiry Management**: Automated expiration tracking and renewal workflows
- **Privacy-First**: Personal data stored off-chain (IPFS/issuer systems), only hashes on-chain

## Architecture

### Smart Contracts

| Contract | Description |
|----------|-------------|
| **skill-certificate** | Mints non-transferable NFT certificates with metadata (skill, score, dates, status). Supports revocation and renewal with lineage tracking. |
| **issuer-registry** | DAO-governed allowlist of authorized credential issuers with roles, accreditation metadata, and enable/disable controls. |
| **verification** | Public read-only endpoints to validate certificate authenticity and status by tokenId or metadata hash. |
| **portfolio-index** | Indexes certificates by holder, issuer, skill taxonomy, and status to power searchable portfolios. |
| **governance-dao** | Manages issuer onboarding, schema versions, expiry policies, and fee structures via proposal/voting mechanism. |

### Data Model

#### On-Chain (Core)
```clarity
{
  tokenId: uint,
  holder: principal,
  issuer: principal,
  skillId: (string-ascii 64),
  level: (optional (string-ascii 32)),
  score: (optional uint),
  issueDate: uint,
  expiryDate: (optional uint),
  status: (string-ascii 16),
  metadataHash: (buff 32),
  metadataCID: (optional (string-ascii 64)),
  prevTokenId: (optional uint)
}
```

#### Off-Chain (IPFS/Issuer DB)
- Complete course/skill details
- Institution information
- Transcript data
- QR artwork
- Full JSON → `metadataHash` anchored on-chain

## Key Features

### For Issuers
- **Batch Minting**: Upload CSV/JSON to mint multiple certificates
- **Revocation Control**: Revoke credentials with reason codes
- **Renewal Management**: Issue updated certificates with lineage tracking
- **Dashboard**: Web interface for issuer operations

### For Learners
- **Digital Portfolio**: View all credentials in one place
- **QR Sharing**: Generate shareable verification links
- **Export Options**: Download CSV/JSON of credential records
- **Wallet Integration**: Manage via Stacks.js-compatible wallets

### For Verifiers
- **Instant Verification**: Scan QR → green/red verdict in <2s
- **Advanced Search**: Filter by skill, level, issuer, date range
- **Public API**: Integration endpoints for recruitment platforms
- **No Authentication Required**: Public read access to verification

## Core Workflows

### 1. Certificate Issuance
```
Issuer prepares metadata → Compute SHA-256 hash → Pin to IPFS
    ↓
Call mint(holder, skillId, metadataHash, CID)
    ↓
Event emitted → Portfolio index updated
```

### 2. Verification (QR)
```
Scan QR code → Gateway resolves tokenId → On-chain read
    ↓
Render: Status + Issuer + Dates + Metadata link
```

### 3. Revocation/Renewal
```
Revoke: Mark status as "revoked" with reason code
Renew: Mint new token → Old token marked "superseded"
```

### 4. Portfolio Query
```
Query portfolio-index by holder/skill filters
    ↓
Return paginated results with transaction references
```

## Governance

### DAO Functions
- **Issuer Onboarding**: Propose/vote on new authorized issuers
- **Schema Versioning**: Update metadata standards
- **Expiry Policies**: Set default expiration periods by skill family
- **Fee Management**: Configure minting and verification fees
- **Slashing**: Disable or penalize abusive issuers

### Voting Mechanism
- Proposal submission with description and parameters
- Voting period (configurable blocks)
- Execution threshold and quorum requirements
- On-chain execution of approved proposals

## Security & Privacy

### Security Measures
- SHA-256 hashing of all metadata
- Issuer key rotation support
- Replay attack protection
- Contract audit requirements
- Role-based access control

### Privacy Protection
- PII stored off-chain only
- On-chain: hashes + minimal identifiers
- Optional ZK proofs for selective disclosure (future)
- GDPR-compliant data handling

## Technical Specifications

### Non-Functional Requirements

| Area | Specification |
|------|---------------|
| **Scalability** | 100k+ certificates/year, paginated queries |
| **Availability** | 99.9% uptime for verification gateway |
| **Performance** | <2s verification response time |
| **Integrity** | Append-only history, immutable lineage |
| **Interoperability** | ESCO/ONET taxonomy support, SIP-009 compatible |

### Technology Stack
- **Blockchain**: Stacks (Bitcoin finality)
- **Smart Contracts**: Clarity language
- **Frontend**: React + Stacks.js
- **Storage**: IPFS/Filecoin for metadata
- **Indexing**: Stacks API + custom mirrors

## Integration Options

### For Learning Platforms
```javascript
// LMS webhook → batch mint
POST /api/mint-batch
{
  "certificates": [
    {
      "holder": "SP2...",
      "skillId": "blockchain-dev-101",
      "score": 95,
      "metadataHash": "0x...",
      "metadataCID": "Qm..."
    }
  ]
}
```

### For Recruitment Sites
```javascript
// OAuth + read-only portfolio access
GET /api/portfolio/{principal}?skillId=python&level=advanced
```

### For Verification
```javascript
// Public verification endpoint
GET /api/verify/{tokenId}
→ { status: "valid", issuer, holder, dates, skill }
```

## Getting Started

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) v1.0+
- [Node.js](https://nodejs.org/) v16+
- [Stacks Wallet](https://www.hiro.so/wallet)

### Installation

```bash
# Clone repository
git clone https://github.com/sha-lommm/proof-of-skill-certchain.git
cd proof-of-skill-certchain

# Install dependencies
npm install

# Check contracts
clarinet check

# Run tests
npm test
```

### Deployment

```bash
# Deploy to devnet
clarinet integrate

# Deploy to testnet
clarinet deploy --testnet

# Deploy to mainnet
clarinet deploy --mainnet
```

## Project Structure

```
proof-of-skill-certchain/
├── contracts/
│   ├── skill-certificate.clar
│   ├── issuer-registry.clar
│   ├── verification.clar
│   ├── portfolio-index.clar
│   └── governance-dao.clar
├── tests/
│   └── *.test.ts
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
├── package.json
└── README.md
```

## Roadmap

### Phase 1 (Current)
- ✅ Core contract implementation
- ✅ Basic issuance and verification
- ✅ Governance framework

### Phase 2
- [ ] Frontend web application
- [ ] QR verification gateway
- [ ] Issuer dashboard
- [ ] API documentation

### Phase 3
- [ ] Mobile wallet integration
- [ ] LMS platform connectors
- [ ] Recruitment site integrations
- [ ] Analytics dashboard

### Phase 4 (Future)
- [ ] ZK selective disclosure proofs
- [ ] Peer endorsement system
- [ ] Off-chain exam oracle integration
- [ ] Multi-chain bridge support

## Use Cases

### Education
- University degrees and diplomas
- Online course completions
- Professional certifications
- Workshop attendance

### Professional Training
- Safety certifications (aviation, construction)
- Technical skill assessments
- Compliance training
- Continuing education credits

### Freelance & Employment
- Verified skill portfolios
- Code bootcamp graduates
- Industry certifications
- Background-checked credentials

## Contributing

We welcome contributions! Please see our contributing guidelines.

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests
5. Submit a pull request

## License

MIT License - see LICENSE file for details

## Support

- **Documentation**: [docs.certchain.io](https://docs.certchain.io)
- **Discord**: [discord.gg/certchain](https://discord.gg/certchain)
- **Twitter**: [@CertChain](https://twitter.com/certchain)
- **Email**: support@certchain.io

## Acknowledgments

Built on [Stacks](https://www.stacks.co/) blockchain with [Clarity](https://clarity-lang.org/) smart contracts.

Funded by: [Grant/Accelerator Names]

## Security

To report security vulnerabilities, please email security@certchain.io

**Do not** create public issues for security vulnerabilities.

---

**CertChain** — Verifiable credentials for the decentralized future
