;; title: savings-oracle
;; version: 1.0.0
;; summary: Feeds and aggregates off-chain data for savings
;; description: Manages oracle data feeds for health savings calculations and distributions

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-price (err u103))
(define-constant err-stale-data (err u104))
(define-constant err-already-voted (err u105))
(define-constant err-threshold-not-met (err u106))
(define-constant err-oracle-exists (err u107))
(define-constant err-oracle-inactive (err u108))

;; Data freshness threshold (blocks)
(define-constant max-data-age u144) ;; ~24 hours

;; data vars
(define-data-var feed-nonce uint u0)
(define-data-var total-oracles uint u0)
(define-data-var active-oracles uint u0)
(define-data-var consensus-threshold uint u3) ;; Minimum oracles for consensus
(define-data-var max-price-deviation uint u10) ;; 10% max deviation

;; data maps
(define-map oracles
  { oracle: principal }
  {
    active: bool,
    reputation: uint,
    total-feeds: uint,
    registered-at: uint,
    last-update: uint
  }
)

(define-map price-feeds
  { feed-id: uint }
  {
    data-type: (string-ascii 32),
    value: uint,
    timestamp: uint,
    oracle: principal,
    verified: bool
  }
)

(define-map consensus-data
  { data-type: (string-ascii 32) }
  {
    value: uint,
    last-update: uint,
    total-submissions: uint,
    confidence-score: uint
  }
)

(define-map oracle-votes
  { data-type: (string-ascii 32), oracle: principal, round: uint }
  { voted: bool, value: uint }
)

(define-map aggregation-rounds
  { data-type: (string-ascii 32) }
  { current-round: uint, votes-count: uint }
)

(define-map data-type-config
  { data-type: (string-ascii 32) }
  { min-value: uint, max-value: uint, update-frequency: uint }
)

(define-map authorized-consumers
  { consumer: principal }
  { authorized: bool }
)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-active-oracle (oracle principal))
  (match (map-get? oracles { oracle: oracle })
    oracle-data (get active oracle-data)
    false
  )
)

(define-private (is-data-fresh (timestamp uint))
  (< (- stacks-block-height timestamp) max-data-age)
)

(define-private (calculate-median (values (list 10 uint)))
  (let
    (
      (length (len values))
    )
    (if (> length u0)
      (unwrap-panic (element-at values (/ length u2)))
      u0
    )
  )
)

(define-private (calculate-confidence (submissions uint) (threshold uint))
  (let
    (
      (score (* (/ submissions threshold) u25))
    )
    (if (>= submissions threshold)
      (if (> score u100) u100 score)
      u0
    )
  )
)

;; public functions
(define-public (register-oracle)
  (begin
    (asserts! (is-none (map-get? oracles { oracle: tx-sender })) err-oracle-exists)
    (map-set oracles
      { oracle: tx-sender }
      {
        active: true,
        reputation: u100,
        total-feeds: u0,
        registered-at: stacks-block-height,
        last-update: stacks-block-height
      }
    )
    (var-set total-oracles (+ (var-get total-oracles) u1))
    (var-set active-oracles (+ (var-get active-oracles) u1))
    (ok true)
  )
)

(define-public (submit-feed (data-type (string-ascii 32)) (value uint))
  (let
    (
      (feed-id (var-get feed-nonce))
      (oracle-data (unwrap! (map-get? oracles { oracle: tx-sender }) err-not-found))
      (config (map-get? data-type-config { data-type: data-type }))
      (round-data (default-to { current-round: u0, votes-count: u0 }
                               (map-get? aggregation-rounds { data-type: data-type })))
    )
    (asserts! (get active oracle-data) err-oracle-inactive)
    (asserts! (> value u0) err-invalid-price)
    (if (is-some config)
      (let ((cfg (unwrap-panic config)))
        (begin
          (asserts! (>= value (get min-value cfg)) err-invalid-price)
          (asserts! (<= value (get max-value cfg)) err-invalid-price)
          true
        )
      )
      true
    )
    (asserts! (is-none (map-get? oracle-votes 
                        { data-type: data-type, oracle: tx-sender, round: (get current-round round-data) }))
              err-already-voted)
    (map-set price-feeds
      { feed-id: feed-id }
      {
        data-type: data-type,
        value: value,
        timestamp: stacks-block-height,
        oracle: tx-sender,
        verified: false
      }
    )
    (map-set oracle-votes
      { data-type: data-type, oracle: tx-sender, round: (get current-round round-data) }
      { voted: true, value: value }
    )
    (map-set oracles
      { oracle: tx-sender }
      (merge oracle-data {
        total-feeds: (+ (get total-feeds oracle-data) u1),
        last-update: stacks-block-height
      })
    )
    (map-set aggregation-rounds
      { data-type: data-type }
      { current-round: (get current-round round-data), votes-count: (+ (get votes-count round-data) u1) }
    )
    (var-set feed-nonce (+ feed-id u1))
    (ok feed-id)
  )
)

(define-public (finalize-round (data-type (string-ascii 32)) (aggregated-value uint))
  (let
    (
      (round-data (unwrap! (map-get? aggregation-rounds { data-type: data-type }) err-not-found))
      (consensus (default-to { value: u0, last-update: u0, total-submissions: u0, confidence-score: u0 }
                             (map-get? consensus-data { data-type: data-type })))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (>= (get votes-count round-data) (var-get consensus-threshold)) err-threshold-not-met)
    (map-set consensus-data
      { data-type: data-type }
      {
        value: aggregated-value,
        last-update: stacks-block-height,
        total-submissions: (+ (get total-submissions consensus) (get votes-count round-data)),
        confidence-score: (calculate-confidence (get votes-count round-data) (var-get consensus-threshold))
      }
    )
    (map-set aggregation-rounds
      { data-type: data-type }
      { current-round: (+ (get current-round round-data) u1), votes-count: u0 }
    )
    (ok true)
  )
)

(define-public (update-oracle-reputation (oracle principal) (reputation-delta int))
  (let
    (
      (oracle-data (unwrap! (map-get? oracles { oracle: oracle }) err-not-found))
      (new-reputation (if (< reputation-delta 0)
                        (if (> (get reputation oracle-data) (to-uint (- 0 reputation-delta)))
                          (- (get reputation oracle-data) (to-uint (- 0 reputation-delta)))
                          u0)
                        (+ (get reputation oracle-data) (to-uint reputation-delta))))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (map-set oracles
      { oracle: oracle }
      (merge oracle-data { reputation: new-reputation })
    )
    (ok new-reputation)
  )
)

(define-public (deactivate-oracle (oracle principal))
  (let
    (
      (oracle-data (unwrap! (map-get? oracles { oracle: oracle }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (map-set oracles
      { oracle: oracle }
      (merge oracle-data { active: false })
    )
    (var-set active-oracles (- (var-get active-oracles) u1))
    (ok true)
  )
)

(define-public (reactivate-oracle (oracle principal))
  (let
    (
      (oracle-data (unwrap! (map-get? oracles { oracle: oracle }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (not (get active oracle-data)) err-oracle-inactive)
    (map-set oracles
      { oracle: oracle }
      (merge oracle-data { active: true })
    )
    (var-set active-oracles (+ (var-get active-oracles) u1))
    (ok true)
  )
)

(define-public (configure-data-type (data-type (string-ascii 32)) (min-value uint) (max-value uint) (update-frequency uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set data-type-config
      { data-type: data-type }
      { min-value: min-value, max-value: max-value, update-frequency: update-frequency }
    )
    (ok true)
  )
)

(define-public (authorize-consumer (consumer principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-consumers
      { consumer: consumer }
      { authorized: true }
    )
    (ok true)
  )
)

(define-public (update-consensus-threshold (new-threshold uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set consensus-threshold new-threshold)
    (ok true)
  )
)

;; read only functions
(define-read-only (get-oracle (oracle principal))
  (ok (map-get? oracles { oracle: oracle }))
)

(define-read-only (get-price-feed (feed-id uint))
  (ok (map-get? price-feeds { feed-id: feed-id }))
)

(define-read-only (get-consensus-data (data-type (string-ascii 32)))
  (ok (map-get? consensus-data { data-type: data-type }))
)

(define-read-only (get-latest-value (data-type (string-ascii 32)))
  (match (map-get? consensus-data { data-type: data-type })
    data
      (if (is-data-fresh (get last-update data))
        (ok (some (get value data)))
        (err err-stale-data))
    (ok none)
  )
)

(define-read-only (get-round-data (data-type (string-ascii 32)))
  (ok (map-get? aggregation-rounds { data-type: data-type }))
)

(define-read-only (get-oracle-vote (data-type (string-ascii 32)) (oracle principal) (round uint))
  (ok (map-get? oracle-votes { data-type: data-type, oracle: oracle, round: round }))
)

(define-read-only (get-data-config (data-type (string-ascii 32)))
  (ok (map-get? data-type-config { data-type: data-type }))
)

(define-read-only (get-total-oracles)
  (ok (var-get total-oracles))
)

(define-read-only (get-active-oracles)
  (ok (var-get active-oracles))
)

(define-read-only (is-oracle-active (oracle principal))
  (ok (is-active-oracle oracle))
)

