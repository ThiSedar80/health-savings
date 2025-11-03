## Summary

This PR introduces the savings-oracle smart contract, a decentralized oracle system for health savings that feeds and aggregates off-chain data. The contract enables fair, transparent savings operations through consensus-driven data validation and multi-oracle aggregation.

## Changes

### Smart Contract: savings-oracle

**Oracle Management:**
- Register trusted oracles with reputation tracking
- Activate/deactivate oracles dynamically
- Track oracle performance and feed submissions
- Reputation-based quality assurance

**Data Feed Submission:**
- Submit off-chain data with type validation
- Prevent duplicate votes per round
- Enforce value range constraints
- Track submission timestamps

**Consensus Mechanism:**
- Multi-oracle aggregation rounds
- Configurable consensus thresholds
- Confidence score calculations
- Automatic round finalization

**Data Validation:**
- Freshness checks (24-hour staleness detection)
- Min/max value validation per data type
- Duplicate vote prevention
- Active oracle verification

**Configuration:**
- Custom data type configurations
- Update frequency management
- Consensus threshold adjustments
- Consumer authorization

## Technical Details

- **Language**: Clarity
- **Lines of Code**: 337
- **Contract Functions**: 10 public, 10 read-only, 4 private
- **Data Structures**: 7 maps for oracles, feeds, consensus, votes, and config

## Testing

Contract passes Clarinet syntax validation with zero errors.

## Security Considerations

- Multi-oracle consensus prevents single point of manipulation
- Reputation system incentivizes honest reporting
- Data freshness checks prevent stale information
- Authorization controls protect admin functions
- Round-based voting prevents spam