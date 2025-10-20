;; Title: odds-calculator
;; Summary: Transparent sports betting platform with provably fair odds and automated payouts
;; Version: 1.0.0

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-GAME-NOT-FOUND (err u101))
(define-constant ERR-INVALID-BET-TYPE (err u102))
(define-constant ERR-INSUFFICIENT-FUNDS (err u103))
(define-constant ERR-BETTING-CLOSED (err u104))
(define-constant ERR-GAME-ALREADY-SETTLED (err u105))
(define-constant ERR-INVALID-ODDS (err u106))
(define-constant ERR-BET-NOT-FOUND (err u107))
(define-constant ERR-MINIMUM-BET (err u108))
(define-constant ERR-MAXIMUM-BET (err u109))
(define-constant ERR-INVALID-OUTCOME (err u110))

;; Contract owner and operators
(define-constant CONTRACT-OWNER tx-sender)
(define-constant HOUSE-EDGE u500) ;; 5% house edge (in basis points)
(define-constant MIN-BET-AMOUNT u1000000) ;; Minimum bet: 1 STX (in microSTX)
(define-constant MAX-BET-AMOUNT u1000000000000) ;; Maximum bet: 1M STX

;; Bet types
(define-constant BET-TYPE-MONEYLINE u1)
(define-constant BET-TYPE-SPREAD u2)
(define-constant BET-TYPE-OVER-UNDER u3)
(define-constant BET-TYPE-PROP u4)

;; Game status
(define-constant GAME-STATUS-UPCOMING u1)
(define-constant GAME-STATUS-LIVE u2)
(define-constant GAME-STATUS-FINISHED u3)
(define-constant GAME-STATUS-CANCELLED u4)

;; Data maps for game management
(define-map games
  { game-id: uint }
  {
    home-team: (string-ascii 50),
    away-team: (string-ascii 50),
    sport: (string-ascii 20),
    start-time: uint,
    status: uint,
    home-score: uint,
    away-score: uint,
    total-points: uint,
    spread-line: int,
    total-line: uint,
    created-by: principal,
    settlement-time: uint
  }
)

;; Odds for different bet types
(define-map game-odds
  { game-id: uint, bet-type: uint }
  {
    home-odds: uint,
    away-odds: uint,
    over-odds: uint,
    under-odds: uint,
    spread-home-odds: uint,
    spread-away-odds: uint,
    last-updated: uint,
    total-volume: uint
  }
)

;; Individual bet tracking
(define-map bets
  { bet-id: uint }
  {
    bettor: principal,
    game-id: uint,
    bet-type: uint,
    selection: uint, ;; 1 for home/over/spread-home, 2 for away/under/spread-away
    amount: uint,
    odds: uint,
    potential-payout: uint,
    placed-at: uint,
    is-settled: bool,
    is-winner: bool,
    payout-amount: uint
  }
)

;; User betting statistics
(define-map user-stats
  { user: principal }
  {
    total-bets: uint,
    total-wagered: uint,
    total-won: uint,
    win-count: uint,
    loss-count: uint,
    pending-bets: uint
  }
)

;; Platform statistics
(define-map platform-stats
  { stat-type: (string-ascii 20) }
  {
    value: uint
  }
)

;; Counters
(define-data-var game-counter uint u0)
(define-data-var bet-counter uint u0)

;; Platform balance tracking
(define-data-var platform-balance uint u0)

;; Administrative functions
(define-public (create-game
  (home-team (string-ascii 50))
  (away-team (string-ascii 50))
  (sport (string-ascii 20))
  (start-time uint)
  (spread-line int)
  (total-line uint)
)
  (let
    (
      (game-id (+ (var-get game-counter) u1))
    )
    (begin
      (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
      (asserts! (> start-time stacks-block-height) ERR-INVALID-ODDS)
      
      ;; Create game
      (map-set games
        { game-id: game-id }
        {
          home-team: home-team,
          away-team: away-team,
          sport: sport,
          start-time: start-time,
          status: GAME-STATUS-UPCOMING,
          home-score: u0,
          away-score: u0,
          total-points: u0,
          spread-line: spread-line,
          total-line: total-line,
          created-by: tx-sender,
          settlement-time: u0
        }
      )
      
      ;; Set initial odds (even odds for demonstration)
      (map-set game-odds
        { game-id: game-id, bet-type: BET-TYPE-MONEYLINE }
        {
          home-odds: u20000, ;; 2.0 odds (in basis points)
          away-odds: u20000,
          over-odds: u0,
          under-odds: u0,
          spread-home-odds: u19500, ;; 1.95 odds
          spread-away-odds: u19500,
          last-updated: stacks-block-height,
          total-volume: u0
        }
      )
      
      (var-set game-counter game-id)
      (ok game-id)
    )
  )
)

(define-public (update-odds
  (game-id uint)
  (bet-type uint)
  (home-odds uint)
  (away-odds uint)
  (over-odds uint)
  (under-odds uint)
  (spread-home-odds uint)
  (spread-away-odds uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? games { game-id: game-id })) ERR-GAME-NOT-FOUND)
    
    (ok (map-set game-odds
      { game-id: game-id, bet-type: bet-type }
      {
        home-odds: home-odds,
        away-odds: away-odds,
        over-odds: over-odds,
        under-odds: under-odds,
        spread-home-odds: spread-home-odds,
        spread-away-odds: spread-away-odds,
        last-updated: stacks-block-height,
        total-volume: (get-current-volume game-id bet-type)
      }
    ))
  )
)

;; Core betting function
(define-public (place-bet
  (game-id uint)
  (bet-type uint)
  (selection uint)
  (amount uint)
  (expected-odds uint)
)
  (let
    (
      (bet-id (+ (var-get bet-counter) u1))
      (game-data (unwrap! (map-get? games { game-id: game-id }) ERR-GAME-NOT-FOUND))
      (odds-data (unwrap! (map-get? game-odds { game-id: game-id, bet-type: bet-type }) ERR-GAME-NOT-FOUND))
      (actual-odds (get-selection-odds odds-data selection))
      (potential-payout (calculate-payout amount actual-odds))
    )
    (begin
      ;; Validation checks
      (asserts! (is-valid-bet-type bet-type) ERR-INVALID-BET-TYPE)
      (asserts! (>= amount MIN-BET-AMOUNT) ERR-MINIMUM-BET)
      (asserts! (<= amount MAX-BET-AMOUNT) ERR-MAXIMUM-BET)
      (asserts! (is-eq (get status game-data) GAME-STATUS-UPCOMING) ERR-BETTING-CLOSED)
      (asserts! (>= actual-odds (- expected-odds u100)) ERR-INVALID-ODDS) ;; Allow 1% slippage
      (asserts! (or (is-eq selection u1) (is-eq selection u2)) ERR-INVALID-OUTCOME)
      
      ;; Transfer bet amount to contract
      (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
      
      ;; Create bet record
      (map-set bets
        { bet-id: bet-id }
        {
          bettor: tx-sender,
          game-id: game-id,
          bet-type: bet-type,
          selection: selection,
          amount: amount,
          odds: actual-odds,
          potential-payout: potential-payout,
          placed-at: stacks-block-height,
          is-settled: false,
          is-winner: false,
          payout-amount: u0
        }
      )
      
      ;; Update user statistics
      (update-user-stats tx-sender amount)
      
      ;; Update game volume
      (update-game-volume game-id bet-type amount)
      
      ;; Update platform balance
      (var-set platform-balance (+ (var-get platform-balance) amount))
      
      ;; Increment bet counter
      (var-set bet-counter bet-id)
      
      (ok bet-id)
    )
  )
)

;; Game settlement function
(define-public (settle-game
  (game-id uint)
  (home-score uint)
  (away-score uint)
)
  (let
    (
      (game-data (unwrap! (map-get? games { game-id: game-id }) ERR-GAME-NOT-FOUND))
      (total-points (+ home-score away-score))
    )
    (begin
      (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status game-data) GAME-STATUS-UPCOMING) ERR-GAME-ALREADY-SETTLED)
      
      ;; Update game with final scores
      (ok (map-set games
        { game-id: game-id }
        (merge game-data {
          status: GAME-STATUS-FINISHED,
          home-score: home-score,
          away-score: away-score,
          total-points: total-points,
          settlement-time: stacks-block-height
        })
      ))
    )
  )
)

;; Helper functions
(define-private (is-valid-bet-type (bet-type uint))
  (or
    (is-eq bet-type BET-TYPE-MONEYLINE)
    (is-eq bet-type BET-TYPE-SPREAD)
    (is-eq bet-type BET-TYPE-OVER-UNDER)
    (is-eq bet-type BET-TYPE-PROP)
  )
)

(define-private (get-selection-odds (odds-data {home-odds: uint, away-odds: uint, over-odds: uint, under-odds: uint, spread-home-odds: uint, spread-away-odds: uint, last-updated: uint, total-volume: uint}) (selection uint))
  (if (is-eq selection u1)
    (get home-odds odds-data)
    (get away-odds odds-data)
  )
)

(define-private (calculate-payout (amount uint) (odds uint))
  (/ (* amount odds) u10000)
)

(define-private (get-current-volume (game-id uint) (bet-type uint))
  (match (map-get? game-odds { game-id: game-id, bet-type: bet-type })
    odds-data (get total-volume odds-data)
    u0
  )
)

(define-private (update-user-stats (user principal) (amount uint))
  (match (map-get? user-stats { user: user })
    existing-stats
    (map-set user-stats
      { user: user }
      {
        total-bets: (+ (get total-bets existing-stats) u1),
        total-wagered: (+ (get total-wagered existing-stats) amount),
        total-won: (get total-won existing-stats),
        win-count: (get win-count existing-stats),
        loss-count: (get loss-count existing-stats),
        pending-bets: (+ (get pending-bets existing-stats) u1)
      }
    )
    (map-set user-stats
      { user: user }
      {
        total-bets: u1,
        total-wagered: amount,
        total-won: u0,
        win-count: u0,
        loss-count: u0,
        pending-bets: u1
      }
    )
  )
)

(define-private (update-game-volume (game-id uint) (bet-type uint) (amount uint))
  (match (map-get? game-odds { game-id: game-id, bet-type: bet-type })
    odds-data
    (map-set game-odds
      { game-id: game-id, bet-type: bet-type }
      (merge odds-data { total-volume: (+ (get total-volume odds-data) amount) })
    )
    false
  )
)


(define-public (claim-winnings (bet-id uint))
  (let
    (
      (bet-data (unwrap! (map-get? bets { bet-id: bet-id }) ERR-BET-NOT-FOUND))
    )
    (begin
      (asserts! (is-eq (get bettor bet-data) tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (get is-settled bet-data) ERR-GAME-NOT-FOUND)
      (asserts! (get is-winner bet-data) ERR-INVALID-OUTCOME)
      (asserts! (is-eq (get payout-amount bet-data) u0) ERR-GAME-ALREADY-SETTLED)
      
      ;; Transfer winnings
      (try! (as-contract (stx-transfer? (get potential-payout bet-data) tx-sender (get bettor bet-data))))
      
      ;; Update bet as paid
      (map-set bets
        { bet-id: bet-id }
        (merge bet-data { payout-amount: (get potential-payout bet-data) })
      )
      
      (ok (get potential-payout bet-data))
    )
  )
)

;; Read-only functions
(define-read-only (get-game (game-id uint))
  (map-get? games { game-id: game-id })
)

(define-read-only (get-game-odds (game-id uint) (bet-type uint))
  (map-get? game-odds { game-id: game-id, bet-type: bet-type })
)

(define-read-only (get-bet (bet-id uint))
  (map-get? bets { bet-id: bet-id })
)

(define-read-only (get-user-stats (user principal))
  (map-get? user-stats { user: user })
)

(define-read-only (get-platform-balance)
  (var-get platform-balance)
)

(define-read-only (calculate-transparent-odds (base-probability uint) (total-volume uint) (house-edge uint))
  (let
    (
      (fair-odds (/ u10000 base-probability)) ;; Convert probability to odds
      (odds-with-edge (- fair-odds (/ (* fair-odds house-edge) u10000)))
    )
    odds-with-edge
  )
)

(define-read-only (get-game-count)
  (var-get game-counter)
)

(define-read-only (get-bet-count)
  (var-get bet-counter)
)
