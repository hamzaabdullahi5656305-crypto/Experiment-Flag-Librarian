# Experiment-Flag-Librarian

A decentralized feature flag management system built on the Stacks blockchain using Clarity smart contracts. This project provides a central registry for feature flags and experiments across distributed applications, enabling teams to discover, manage, and audit feature flags with blockchain-based transparency and accountability.

## Overview

The Experiment-Flag-Librarian system consists of two core smart contracts that work together to provide comprehensive feature flag management:

1. **Inventory Indexer** - Discovers and catalogs feature flags across repositories and services
2. **Compliance Auditor** - Enforces governance rules including ownership, expiry dates, and cleanup SLAs

## Features

### Inventory Management
- Register and track feature flags across multiple repositories
- Associate flags with specific services and environments
- Query flags by repository, service, or status
- Track flag metadata including creation date and last update

### Compliance & Governance
- Enforce flag ownership requirements
- Set and monitor expiry dates for temporary flags
- Track cleanup SLAs and flag lifecycle
- Audit flag compliance status
- Generate compliance reports

## Architecture

The system uses a decentralized approach where:
- All flag data is stored on-chain for transparency
- Multiple services can register their flags independently
- Compliance rules are enforced at the contract level
- No central authority is required for operation

## Smart Contracts

### inventory-indexer.clar
Manages the discovery and registration of feature flags. Provides functions to:
- Add new flags to the registry
- Update flag metadata
- Query flags by various criteria
- Track flag status and location

### compliance-auditor.clar
Enforces governance policies on registered flags. Provides functions to:
- Set ownership and responsibility
- Define expiry dates and cleanup schedules
- Check compliance status
- Generate audit reports
- Track violations and enforcement actions

## Getting Started

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js and npm (for testing)
- Git

### Installation

```bash
git clone <repository-url>
cd Experiment-Flag-Librarian
npm install
```

### Development

Check contract syntax:
```bash
clarinet check
```

Run tests:
```bash
npm test
```

### Usage Example

1. Register a feature flag in the inventory:
```clarity
(contract-call? .inventory-indexer register-flag 
  "new-checkout-flow" 
  "ecommerce-service" 
  "production")
```

2. Set compliance requirements:
```clarity
(contract-call? .compliance-auditor set-flag-owner 
  "new-checkout-flow" 
  tx-sender)

(contract-call? .compliance-auditor set-expiry-date 
  "new-checkout-flow" 
  u1735689600) ;; Unix timestamp
```

3. Check compliance status:
```clarity
(contract-call? .compliance-auditor get-compliance-status 
  "new-checkout-flow")
```

## Use Cases

- **Microservices Architecture**: Track feature flags across distributed services
- **Multi-team Organizations**: Enforce ownership and accountability
- **Regulatory Compliance**: Maintain auditable records of feature deployments
- **Technical Debt Management**: Track and enforce cleanup of experimental features
- **DevOps Governance**: Ensure flags don't linger indefinitely in production

## Benefits of Blockchain-Based Flag Management

- **Immutable Audit Trail**: All flag changes are permanently recorded
- **Decentralized Control**: No single point of failure
- **Transparent Governance**: Rules are enforced by smart contracts
- **Cross-Organization Visibility**: Share flag information across team boundaries
- **Automated Compliance**: Smart contracts enforce policies automatically

## Project Structure

```
Experiment-Flag-Librarian/
├── contracts/
│   ├── inventory-indexer.clar
│   └── compliance-auditor.clar
├── tests/
│   ├── inventory-indexer.test.ts
│   └── compliance-auditor.test.ts
├── settings/
│   ├── Devnet.toml
│   ├── Testnet.toml
│   └── Mainnet.toml
├── Clarinet.toml
├── package.json
└── README.md
```

## Contributing

Contributions are welcome! Please ensure:
- All contracts pass `clarinet check`
- Tests are included for new features
- Code follows Clarity best practices
- Documentation is updated

## License

MIT License

## Support

For issues, questions, or contributions, please open an issue in the repository.

---

Built with [Clarinet](https://github.com/hirosystems/clarinet) and [Clarity](https://clarity-lang.org/)
