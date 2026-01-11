;; STX-Backed Stablecoin Lending Protocol Smart Contract
;; 
;; Decentralized lending platform enabling users to borrow stablecoins against STX collateral.
;; Features over-collateralization requirements, oracle-based price feeds, automated liquidations,
;; and governance controls for system parameters. Borrowers maintain collateral ownership while
;; accessing liquidity through overcollateralized loans with real-time health monitoring.

;; Error constants for transaction failures
(define-constant ERR-UNAUTHORIZED-ACCESS u1)
(define-constant ERR-INSUFFICIENT-COLLATERAL-BALANCE u2)
(define-constant ERR-INSUFFICIENT-PROTOCOL-LIQUIDITY u3)
(define-constant ERR-INADEQUATE-COLLATERAL-RATIO u4)
(define-constant ERR-BORROWER-ACCOUNT-NOT-FOUND u5)
(define-constant ERR-BORROWER-ACCOUNT-ALREADY-EXISTS u6)
(define-constant ERR-INVALID-TRANSACTION-AMOUNT u7)
(define-constant ERR-LIQUIDATION-CONDITIONS-NOT-MET u8)
(define-constant ERR-PROTOCOL-FEE-EXCEEDS-MAXIMUM u9)
(define-constant ERR-ZERO-AMOUNT-NOT-ALLOWED u10)

;; Protocol risk and collateralization parameters
(define-constant min-collateral-percentage u150)
(define-constant liquidation-threshold-percentage u130)
(define-constant max-uint u340282366920938463463374607431768211455)
(define-constant max-protocol-fee-percentage u10)
(define-constant default-fee-percentage u1)

;; Protocol state management variables
(define-data-var protocol-owner principal tx-sender)
(define-data-var total-locked-collateral uint u0)
(define-data-var total-borrowed-amount uint u0)
(define-data-var total-active-positions uint u0)
(define-data-var protocol-fee-percentage uint default-fee-percentage)

;; Data structure for individual borrower loan positions
(define-map lending-positions
  { user-wallet: principal }
  {
    collateral-amount: uint,
    borrowed-amount: uint,
    last-update-block: uint
  }
)

;; Oracle price feed data for asset valuations
(define-map price-feeds
  { ticker-symbol: (string-ascii 32) }
  { price-usd-cents: uint }
)

;; Retrieves lending position data for specified user wallet address
(define-read-only (get-user-position (user-wallet principal))
  (map-get? lending-positions { user-wallet: user-wallet })
)

;; Returns current STX price in USD cents from oracle feed
(define-read-only (get-stx-price)
  (default-to u100 
    (get price-usd-cents 
      (map-get? price-feeds { ticker-symbol: "STX" })))
)

;; Calculates collateralization percentage for user position
(define-read-only (calculate-collateral-percentage (user-wallet principal))
  (let (
    (user-position (get-user-position user-wallet))
  )
  (match user-position
    position-info
    (let (
      (collateral-value-usd (* (get collateral-amount position-info) (get-stx-price)))
      (debt-value-usd (get borrowed-amount position-info))
    )
    (if (is-eq debt-value-usd u0)
      u0
      (/ (* collateral-value-usd u100) debt-value-usd)))
    u0
  ))
)

;; Determines maximum borrowing capacity based on collateral value
(define-read-only (calculate-max-borrow-amount (user-wallet principal))
  (let (
    (user-position (get-user-position user-wallet))
  )
  (match user-position
    position-info
    (let (
      (collateral-value-usd (* (get collateral-amount position-info) (get-stx-price)))
    )
    (/ (* collateral-value-usd u100) min-collateral-percentage))
    u0
  ))
)

;; Checks if user position is eligible for liquidation
(define-read-only (is-position-liquidatable (user-wallet principal))
  (let (
    (current-collateral-ratio (calculate-collateral-percentage user-wallet))
  )
  (and 
    (> current-collateral-ratio u0)
    (< current-collateral-ratio liquidation-threshold-percentage)
  ))
)

;; Computes position health factor indicating distance from liquidation
(define-read-only (calculate-health-factor (user-wallet principal))
  (let (
    (current-collateral-ratio (calculate-collateral-percentage user-wallet))
  )
  (if (is-eq current-collateral-ratio u0)
    u0
    (/ (* current-collateral-ratio u100) liquidation-threshold-percentage)
  ))
)

;; Initializes new lending position for caller
(define-public (create-lending-position)
  (let (
    (caller-wallet tx-sender)
  )
  (asserts! (is-none (get-user-position caller-wallet)) 
            (err ERR-BORROWER-ACCOUNT-ALREADY-EXISTS))
  
  (map-set lending-positions
    { user-wallet: caller-wallet }
    {
      collateral-amount: u0,
      borrowed-amount: u0,
      last-update-block: block-height
    }
  )
  
  (var-set total-active-positions 
           (+ (var-get total-active-positions) u1))
  (ok true))
)

;; Adds STX collateral to caller's lending position
(define-public (add-collateral (amount-to-deposit uint))
  (let (
    (caller-wallet tx-sender)
    (existing-position (unwrap! (get-user-position caller-wallet) 
                               (err ERR-BORROWER-ACCOUNT-NOT-FOUND)))
    (current-collateral (get collateral-amount existing-position))
  )
  (asserts! (> amount-to-deposit u0) (err ERR-ZERO-AMOUNT-NOT-ALLOWED))
  
  (asserts! (<= (+ current-collateral amount-to-deposit) max-uint) 
            (err ERR-INVALID-TRANSACTION-AMOUNT))
  (asserts! (<= (+ (var-get total-locked-collateral) amount-to-deposit) max-uint) 
            (err ERR-INVALID-TRANSACTION-AMOUNT))
  
  (try! (stx-transfer? amount-to-deposit caller-wallet (as-contract tx-sender)))
  
  (map-set lending-positions
    { user-wallet: caller-wallet }
    {
      collateral-amount: (+ current-collateral amount-to-deposit),
      borrowed-amount: (get borrowed-amount existing-position),
      last-update-block: block-height
    }
  )
  
  (var-set total-locked-collateral 
           (+ (var-get total-locked-collateral) amount-to-deposit))
  (ok true))
)

;; Withdraws collateral while maintaining minimum collateral requirements
(define-public (remove-collateral (amount-to-withdraw uint))
  (let (
    (caller-wallet tx-sender)
    (existing-position (unwrap! (get-user-position caller-wallet) 
                               (err ERR-BORROWER-ACCOUNT-NOT-FOUND)))
    (current-collateral (get collateral-amount existing-position))
    (current-debt (get borrowed-amount existing-position))
  )
    (asserts! (> amount-to-withdraw u0) (err ERR-ZERO-AMOUNT-NOT-ALLOWED))
    (asserts! (<= amount-to-withdraw current-collateral) 
              (err ERR-INSUFFICIENT-COLLATERAL-BALANCE))
    
    (let (
      (new-collateral-balance (- current-collateral amount-to-withdraw))
      (new-collateral-value (* new-collateral-balance (get-stx-price)))
      (new-collateral-ratio (if (is-eq current-debt u0)
                                    u0
                                    (/ (* new-collateral-value u100) current-debt)))
    )
      (asserts! (or (is-eq current-debt u0) 
                    (>= new-collateral-ratio min-collateral-percentage)) 
                (err ERR-INADEQUATE-COLLATERAL-RATIO))
      
      (try! (as-contract (stx-transfer? amount-to-withdraw 
                                       (as-contract tx-sender) 
                                       caller-wallet)))
      
      (map-set lending-positions
        { user-wallet: caller-wallet }
        {
          collateral-amount: new-collateral-balance,
          borrowed-amount: current-debt,
          last-update-block: block-height
        }
      )
      
      (var-set total-locked-collateral 
               (- (var-get total-locked-collateral) amount-to-withdraw))
      (ok true)
    ))
)

;; Borrows stablecoins against deposited collateral
(define-public (borrow-against-collateral (amount-to-borrow uint))
  (let (
    (caller-wallet tx-sender)
    (existing-position (unwrap! (get-user-position caller-wallet) 
                               (err ERR-BORROWER-ACCOUNT-NOT-FOUND)))
    (current-collateral (get collateral-amount existing-position))
    (current-debt (get borrowed-amount existing-position))
  )
  (asserts! (> amount-to-borrow u0) (err ERR-ZERO-AMOUNT-NOT-ALLOWED))
  
  (asserts! (<= (+ current-debt amount-to-borrow) max-uint) 
            (err ERR-INVALID-TRANSACTION-AMOUNT))
  
  (let (
    (collateral-value-usd (* current-collateral (get-stx-price)))
    (max-borrowable-value (/ (* collateral-value-usd u100) min-collateral-percentage))
    (new-total-debt (+ current-debt amount-to-borrow))
  )
    (asserts! (<= new-total-debt max-borrowable-value) 
              (err ERR-INADEQUATE-COLLATERAL-RATIO))
    
    (asserts! (<= amount-to-borrow (stx-get-balance (as-contract tx-sender))) 
              (err ERR-INSUFFICIENT-PROTOCOL-LIQUIDITY))
    
    (try! (as-contract (stx-transfer? amount-to-borrow 
                                     (as-contract tx-sender) 
                                     caller-wallet)))
    
    (map-set lending-positions
      { user-wallet: caller-wallet }
      {
        collateral-amount: current-collateral,
        borrowed-amount: new-total-debt,
        last-update-block: block-height
      }
    )
    
    (var-set total-borrowed-amount 
             (+ (var-get total-borrowed-amount) amount-to-borrow))
    (ok true)
  ))
)

;; Repays borrowed amount with protocol fee deduction
(define-public (repay-loan (amount-to-repay uint))
  (let (
    (caller-wallet tx-sender)
    (existing-position (unwrap! (get-user-position caller-wallet) 
                               (err ERR-BORROWER-ACCOUNT-NOT-FOUND)))
    (current-debt (get borrowed-amount existing-position))
  )
  (asserts! (> amount-to-repay u0) (err ERR-ZERO-AMOUNT-NOT-ALLOWED))
  
  (let (
    (actual-repayment (if (> amount-to-repay current-debt) 
                              current-debt 
                              amount-to-repay))
    (fee-amount (/ (* actual-repayment (var-get protocol-fee-percentage)) u100))
    (principal-reduction (- actual-repayment fee-amount))
  )
    (try! (stx-transfer? actual-repayment caller-wallet (as-contract tx-sender)))
    
    (map-set lending-positions
      { user-wallet: caller-wallet }
      {
        collateral-amount: (get collateral-amount existing-position),
        borrowed-amount: (- current-debt principal-reduction),
        last-update-block: block-height
      }
    )
    
    (var-set total-borrowed-amount 
             (- (var-get total-borrowed-amount) principal-reduction))
    (ok true)
  ))
)

;; Liquidates undercollateralized position by repaying debt and claiming collateral
(define-public (liquidate-position (borrower-wallet principal))
  (let (
    (liquidator-wallet tx-sender)
  )
  (asserts! (is-position-liquidatable borrower-wallet) 
            (err ERR-LIQUIDATION-CONDITIONS-NOT-MET))
  
  (let (
    (borrower-position (unwrap! (get-user-position borrower-wallet) 
                             (err ERR-BORROWER-ACCOUNT-NOT-FOUND)))
    (collateral-to-claim (get collateral-amount borrower-position))
    (debt-to-repay (get borrowed-amount borrower-position))
  )
    (asserts! (> collateral-to-claim u0) (err ERR-INVALID-TRANSACTION-AMOUNT))
    (asserts! (> debt-to-repay u0) (err ERR-INVALID-TRANSACTION-AMOUNT))
    
    (let (
      (collateral-value-usd (* collateral-to-claim (get-stx-price)))
      (actual-collateral-ratio (/ (* collateral-value-usd u100) debt-to-repay))
    )
      (asserts! (< actual-collateral-ratio liquidation-threshold-percentage) 
                (err ERR-LIQUIDATION-CONDITIONS-NOT-MET))
      
      (try! (stx-transfer? debt-to-repay liquidator-wallet (as-contract tx-sender)))
      
      (try! (as-contract (stx-transfer? collateral-to-claim 
                                       (as-contract tx-sender) 
                                       liquidator-wallet)))
      
      (map-set lending-positions
        { user-wallet: borrower-wallet }
        {
          collateral-amount: u0,
          borrowed-amount: u0,
          last-update-block: block-height
        }
      )
      
      (var-set total-locked-collateral 
               (- (var-get total-locked-collateral) collateral-to-claim))
      (var-set total-borrowed-amount 
               (- (var-get total-borrowed-amount) debt-to-repay))
      (ok true)
    )))
)

;; Updates oracle price feed for specified asset ticker
(define-public (update-price-feed (ticker-symbol (string-ascii 32)) (new-price-cents uint))
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) 
              (err ERR-UNAUTHORIZED-ACCESS))
    
    (asserts! (> new-price-cents u0) (err ERR-ZERO-AMOUNT-NOT-ALLOWED))
    (asserts! (> (len ticker-symbol) u0) (err ERR-INVALID-TRANSACTION-AMOUNT))
    
    (map-set price-feeds 
      { ticker-symbol: ticker-symbol } 
      { price-usd-cents: new-price-cents }
    )
    (ok true)
  )
)

;; Adjusts protocol fee percentage charged on loan repayments
(define-public (set-protocol-fee (new-fee-percentage uint))
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) 
              (err ERR-UNAUTHORIZED-ACCESS))
    
    (asserts! (<= new-fee-percentage max-protocol-fee-percentage) 
              (err ERR-PROTOCOL-FEE-EXCEEDS-MAXIMUM))
    
    (var-set protocol-fee-percentage new-fee-percentage)
    (ok true))
)

;; Transfers protocol ownership to new address
(define-public (transfer-ownership (new-owner-wallet principal))
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) 
              (err ERR-UNAUTHORIZED-ACCESS))
    
    (asserts! (not (is-eq new-owner-wallet 'SP000000000000000000002Q6VF78)) 
              (err ERR-UNAUTHORIZED-ACCESS))
    
    (var-set protocol-owner new-owner-wallet)
    (ok true))
)

;; Returns comprehensive protocol statistics and metrics
(define-read-only (get-protocol-stats)
  {
    total-collateral: (var-get total-locked-collateral),
    total-debt: (var-get total-borrowed-amount),
    active-positions: (var-get total-active-positions),
    fee-percentage: (var-get protocol-fee-percentage),
    owner: (var-get protocol-owner),
    utilization-rate: (calculate-utilization-rate),
    stx-price: (get-stx-price)
  }
)

;; Calculates protocol utilization rate as percentage
(define-read-only (calculate-utilization-rate)
  (let (
    (total-collateral-value (* (var-get total-locked-collateral) (get-stx-price)))
    (total-debt-value (var-get total-borrowed-amount))
  )
  (if (is-eq total-collateral-value u0)
    u0
    (/ (* total-debt-value u100) total-collateral-value)
  ))
)

;; Retrieves detailed position information with risk metrics
(define-read-only (get-position-details (user-wallet principal))
  (let (
    (user-position (get-user-position user-wallet))
  )
  (match user-position
    position-info
    {
      collateral: (get collateral-amount position-info),
      debt: (get borrowed-amount position-info),
      last-activity: (get last-update-block position-info),
      health-factor: (calculate-health-factor user-wallet),
      collateral-ratio: (calculate-collateral-percentage user-wallet),
      max-borrow: (calculate-max-borrow-amount user-wallet),
      liquidatable: (is-position-liquidatable user-wallet)
    }
    {
      collateral: u0,
      debt: u0,
      last-activity: u0,
      health-factor: u0,
      collateral-ratio: u0,
      max-borrow: u0,
      liquidatable: false
    }
  ))
)