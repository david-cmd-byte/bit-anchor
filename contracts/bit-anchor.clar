;; Title: BitAnchor Protocol
;; Summary: Next-generation Bitcoin-backed synthetic USD protocol on Stacks
;; Description: BitAnchor revolutionizes DeFi by creating a trustless bridge between 
;;              Bitcoin's store of value and dollar-denominated digital assets. Through 
;;              sophisticated over-collateralization mechanics and real-time price oracles,
;;              users can unlock Bitcoin's liquidity without selling their holdings.
;;              Built on Stacks for native Bitcoin settlement with enterprise-grade
;;              risk management, automated liquidation engines, and yield-optimized
;;              interest models for institutional and retail participants.

;; ERROR CODES & PROTOCOL CONSTANTS

;; Core error definitions for robust error handling
(define-constant ERR-NOT-AUTHORIZED (err u1000))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u1001))
(define-constant ERR-POSITION-NOT-FOUND (err u1002))
(define-constant ERR-UNDERCOLLATERALIZED (err u1003))
(define-constant ERR-MINIMUM-LOAN-REQUIRED (err u1004))
(define-constant ERR-INSUFFICIENT-DEBT (err u1005))
(define-constant ERR-PRICE-EXPIRED (err u1006))
(define-constant ERR-PROTOCOL-PAUSED (err u1007))
(define-constant ERR-INVALID-AMOUNT (err u1008))
(define-constant ERR-NO-PRICE-DATA (err u1009))

;; PROTOCOL PARAMETERS & RISK MANAGEMENT

;; Collateralization and liquidation risk parameters
(define-constant COLLATERAL-RATIO u150) ;; 150% minimum collateral ratio (1.5x)
(define-constant LIQUIDATION-THRESHOLD u120) ;; 120% liquidation threshold
(define-constant LIQUIDATION-PENALTY u10) ;; 10% liquidation penalty

;; Loan and pricing validation parameters
(define-constant MINIMUM_LOAN_AMOUNT u100000000) ;; 100 synthetic USD (8 decimals)
(define-constant PRICE_EXPIRY u86400) ;; 24-hour price feed validity window

;; Dynamic interest rate model parameters
(define-constant INTEREST_RATE_PER_BLOCK u5) ;; 0.0005% per block (~10% APR)
(define-constant INTEREST_RATE_DENOMINATOR u1000000) ;; Interest precision multiplier

;; PROTOCOL STATE MANAGEMENT

;; Administrative control variables
(define-data-var protocol-owner principal tx-sender)
(define-data-var protocol-paused bool false)

;; Global financial state tracking
(define-data-var total-debt uint u0) ;; Total synthetic USD debt outstanding
(define-data-var total-collateral uint u0) ;; Total Bitcoin collateral locked
(define-data-var stability-fee uint u0) ;; Accumulated protocol revenue
(define-data-var last-accrual-block uint stacks-block-height) ;; Interest calculation checkpoint

;; Oracle price feed management
(define-data-var btc-price-in-usd (optional {
  price: uint,
  timestamp: uint,
}) none)

;; Real-time BTC/USD price data

;; Testing and development utilities
(define-data-var current-time uint u0) ;; Mock timestamp for testing

;; DATA STRUCTURES & TOKEN DEFINITIONS

;; Individual user position tracking with interest accrual
(define-map positions
  principal
  {
    collateral: uint, ;; Bitcoin collateral amount (satoshis)
    debt: uint, ;; Synthetic USD debt amount
    last-update-block: uint, ;; Block height for interest calculation
  }
)

;; Synthetic USD fungible token implementation
(define-fungible-token bitanchor-usd)

;; ADMINISTRATIVE & GOVERNANCE FUNCTIONS

;; Transfer protocol ownership with authorization check
(define-public (set-protocol-owner (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) ERR-NOT-AUTHORIZED)
    (ok (var-set protocol-owner new-owner))
  )
)

;; Emergency protocol pause mechanism for crisis management
(define-public (pause-protocol (paused bool))
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) ERR-NOT-AUTHORIZED)
    (ok (var-set protocol-paused paused))
  )
)

;; Update Bitcoin price feed from authorized oracle
(define-public (update-btc-price
    (price uint)
    (timestamp uint)
  )
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (> price u0) ERR-INVALID-AMOUNT)
    (var-set btc-price-in-usd
      (some {
        price: price,
        timestamp: timestamp,
      })
    )
    (ok true)
  )
)

;; Development utility for timestamp manipulation in testing
(define-public (set-current-time (time uint))
  (begin
    (asserts! (is-eq tx-sender (var-get protocol-owner)) ERR-NOT-AUTHORIZED)
    (ok (var-set current-time time))
  )
)

;; CORE UTILITY & CALCULATION FUNCTIONS

;; Calculate USD value of Bitcoin collateral at current price
(define-private (collateral-value
    (collateral-amount uint)
    (price uint)
  )
  (* collateral-amount price)
)

;; Determine minimum collateral required for debt amount
(define-private (required-collateral
    (debt-amount uint)
    (price uint)
  )
  (/ (* debt-amount COLLATERAL-RATIO) (/ price u100))
)

;; Validate position safety against liquidation threshold
(define-private (is-position-safe
    (user principal)
    (btc-price uint)
  )
  (let (
      (position (unwrap! (map-get? positions user) false))
      (debt (get debt position))
      (collateral (get collateral position))
      (collateral-value-usd (collateral-value collateral btc-price))
      (min-collateral-value-usd (/ (* debt COLLATERAL-RATIO) u100))
    )
    (>= collateral-value-usd min-collateral-value-usd)
  )
)

;; Calculate compound interest over specified block period
(define-private (calculate-interest
    (debt uint)
    (blocks-passed uint)
  )
  (/ (* debt (* blocks-passed INTEREST_RATE_PER_BLOCK)) INTEREST_RATE_DENOMINATOR)
)

;; INTEREST ACCRUAL & FINANCIAL MATHEMATICS

;; Accrue interest globally across entire protocol
(define-private (accrue-global-interest)
  (let (
      (current-block stacks-block-height)
      (last-block (var-get last-accrual-block))
      (blocks-passed (- current-block last-block))
      (total-system-debt (var-get total-debt))
      (interest-accrued (calculate-interest total-system-debt blocks-passed))
    )
    (begin
      (if (> blocks-passed u0)
        (begin
          (var-set stability-fee (+ (var-get stability-fee) interest-accrued))
          (var-set total-debt (+ total-system-debt interest-accrued))
          (var-set last-accrual-block current-block)
        )
        false
      )
      true
    )
  )
)