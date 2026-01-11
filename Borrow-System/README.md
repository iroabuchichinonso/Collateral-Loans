# STX-Backed Stablecoin Lending Protocol

## Overview

A decentralized lending platform that enables users to borrow stablecoins against STX collateral. The protocol implements over-collateralization requirements, oracle-based price feeds, automated liquidations, and governance controls for system parameters. Borrowers maintain ownership of their collateral while accessing liquidity through overcollateralized loans with real-time health monitoring.

## Key Features

- Overcollateralized lending against STX deposits
- Oracle-based price feed integration for accurate asset valuation
- Automated liquidation mechanism for undercollateralized positions
- Real-time position health monitoring
- Governance-controlled protocol parameters
- Fee-based repayment system

## Protocol Parameters

### Collateralization Requirements
- Minimum Collateral Ratio: 150%
- Liquidation Threshold: 130%
- Maximum Protocol Fee: 10%
- Default Protocol Fee: 1%

## Core Functions

### Position Management

**create-lending-position**
- Initializes a new lending position for the caller
- Required before depositing collateral or borrowing
- Each wallet can only have one position

**add-collateral (amount-to-deposit: uint)**
- Deposits STX as collateral into the caller's position
- Amount must be greater than zero
- Increases borrowing capacity proportionally

**remove-collateral (amount-to-withdraw: uint)**
- Withdraws STX collateral from the position
- Must maintain minimum collateral ratio if debt exists
- Cannot withdraw more than deposited amount

### Borrowing and Repayment

**borrow-against-collateral (amount-to-borrow: uint)**
- Borrows stablecoins against deposited collateral
- Must maintain 150% minimum collateral ratio
- Limited by protocol liquidity availability

**repay-loan (amount-to-repay: uint)**
- Repays borrowed amount with protocol fee deduction
- Fee is calculated as percentage of repayment amount
- Automatically caps repayment at outstanding debt

### Liquidation

**liquidate-position (borrower-wallet: principal)**
- Liquidates undercollateralized positions below 130% ratio
- Liquidator repays the borrower's debt
- Liquidator receives the borrower's collateral
- Resets the liquidated position to zero

## Administrative Functions

**update-price-feed (ticker-symbol: string-ascii, new-price-cents: uint)**
- Updates oracle price feed for specified asset
- Only callable by protocol owner
- Price must be greater than zero

**set-protocol-fee (new-fee-percentage: uint)**
- Adjusts the protocol fee percentage
- Must not exceed maximum fee of 10%
- Only callable by protocol owner

**transfer-ownership (new-owner-wallet: principal)**
- Transfers protocol ownership to new address
- Cannot transfer to burn address
- Only callable by current owner

## Read-Only Functions

**get-user-position (user-wallet: principal)**
- Returns lending position data for specified user
- Shows collateral amount, borrowed amount, and last update block

**get-stx-price**
- Returns current STX price in USD cents from oracle
- Defaults to 100 cents if no price feed exists

**calculate-collateral-percentage (user-wallet: principal)**
- Calculates current collateralization ratio
- Returns percentage value (e.g., 150 = 150%)

**calculate-max-borrow-amount (user-wallet: principal)**
- Determines maximum borrowing capacity based on collateral
- Accounts for minimum collateral ratio requirement

**is-position-liquidatable (user-wallet: principal)**
- Checks if position falls below liquidation threshold
- Returns true if collateral ratio is below 130%

**calculate-health-factor (user-wallet: principal)**
- Computes position health relative to liquidation threshold
- Higher values indicate safer positions

**get-protocol-stats**
- Returns comprehensive protocol metrics including total collateral, total debt, active positions, fee percentage, utilization rate, and STX price

**get-position-details (user-wallet: principal)**
- Provides detailed position information with risk metrics
- Includes health factor, collateral ratio, max borrow capacity, and liquidation status

## Error Codes

- ERR-UNAUTHORIZED-ACCESS (u1): Caller lacks required permissions
- ERR-INSUFFICIENT-COLLATERAL-BALANCE (u2): Insufficient collateral for withdrawal
- ERR-INSUFFICIENT-PROTOCOL-LIQUIDITY (u3): Protocol lacks funds for borrow request
- ERR-INADEQUATE-COLLATERAL-RATIO (u4): Action would violate minimum collateral requirements
- ERR-BORROWER-ACCOUNT-NOT-FOUND (u5): Position does not exist for user
- ERR-BORROWER-ACCOUNT-ALREADY-EXISTS (u6): Position already exists for user
- ERR-INVALID-TRANSACTION-AMOUNT (u7): Invalid or overflow amount
- ERR-LIQUIDATION-CONDITIONS-NOT-MET (u8): Position not eligible for liquidation
- ERR-PROTOCOL-FEE-EXCEEDS-MAXIMUM (u9): Fee percentage exceeds allowed maximum
- ERR-ZERO-AMOUNT-NOT-ALLOWED (u10): Zero amount not permitted for operation

## Usage Example

### Opening a Position and Borrowing

1. Create a lending position
2. Deposit STX collateral (e.g., 1000 STX)
3. Borrow stablecoins up to maximum capacity
4. Monitor health factor to avoid liquidation
5. Repay loan and withdraw collateral when desired

### Example Flow

```clarity
;; Step 1: Create position
(contract-call? .lending-protocol create-lending-position)

;; Step 2: Add 1000 STX as collateral
(contract-call? .lending-protocol add-collateral u1000000000)

;; Step 3: Borrow against collateral
(contract-call? .lending-protocol borrow-against-collateral u50000000)

;; Step 4: Check position health
(contract-call? .lending-protocol get-position-details tx-sender)

;; Step 5: Repay loan
(contract-call? .lending-protocol repay-loan u50000000)

;; Step 6: Withdraw collateral
(contract-call? .lending-protocol remove-collateral u1000000000)
```

## Risk Management

### For Borrowers
- Maintain collateral ratio well above 150% to avoid liquidation risk
- Monitor health factor regularly, especially during price volatility
- Consider partial repayments to improve position health
- Keep buffer above liquidation threshold of 130%

### For Liquidators
- Monitor positions approaching liquidation threshold
- Ensure sufficient funds to repay borrower's debt
- Account for gas costs when calculating profitability
- Act quickly as positions may be liquidated by others

## Security Considerations

- All amounts must be non-zero to prevent invalid state
- Overflow protection implemented for arithmetic operations
- Position cannot be created if already exists
- Only owner can update critical protocol parameters
- Liquidations only execute when conditions are met
- Collateral withdrawals respect minimum ratio requirements

## Protocol Metrics

The protocol tracks and exposes several key metrics:
- Total locked collateral across all positions
- Total borrowed amount outstanding
- Number of active positions
- Current protocol utilization rate
- Real-time STX price from oracle