;; Raffle Smart Contract
;; A robust raffle system with entry fees, winner selection, and prize distribution

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-ENTERED (err u102))
(define-constant ERR-RAFFLE-CLOSED (err u103))
(define-constant ERR-RAFFLE-ACTIVE (err u104))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u105))
(define-constant ERR-NO-PARTICIPANTS (err u106))
(define-constant ERR-ALREADY-DRAWN (err u107))
(define-constant ERR-TRANSFER-FAILED (err u108))
(define-constant ERR-INVALID-AMOUNT (err u109))

;; Data Variables
(define-data-var raffle-id uint u0)
(define-data-var entry-fee uint u1000000) ;; 1 STX in microSTX
(define-data-var max-participants uint u100)
(define-data-var raffle-active bool false)
(define-data-var winner (optional principal) none)
(define-data-var total-prize uint u0)
(define-data-var owner-fee-percentage uint u5) ;; 5% owner fee

;; Data Maps
(define-map participants uint (list 100 principal))
(define-map participant-count uint uint)
(define-map user-entries principal uint)
(define-map raffle-history uint {
    winner: (optional principal),
    prize: uint,
    participants: uint,
    entry-fee: uint,
    timestamp: uint
})

;; Read-only functions
(define-read-only (get-raffle-info)
    {
        raffle-id: (var-get raffle-id),
        entry-fee: (var-get entry-fee),
        max-participants: (var-get max-participants),
        active: (var-get raffle-active),
        winner: (var-get winner),
        total-prize: (var-get total-prize),
        participant-count: (default-to u0 (map-get? participant-count (var-get raffle-id)))
    }
)

(define-read-only (get-participants (raffle-id-input uint))
    (default-to (list) (map-get? participants raffle-id-input))
)

(define-read-only (get-participant-count (raffle-id-input uint))
    (default-to u0 (map-get? participant-count raffle-id-input))
)

(define-read-only (has-user-entered (user principal))
    (is-some (map-get? user-entries user))
)

(define-read-only (get-raffle-history (raffle-id-input uint))
    (map-get? raffle-history raffle-id-input)
)

(define-read-only (get-contract-balance)
    (stx-get-balance (as-contract tx-sender))
)

;; Private functions
(define-private (is-owner)
    (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (add-participant-to-list (current-list (list 100 principal)) (new-participant principal))
    (unwrap! (as-max-len? (append current-list new-participant) u100) current-list)
)

;; Fixed random number generation using proper Clarity built-in functions
(define-private (generate-random-index (max-val uint))
    (let ((block-hash (unwrap-panic (get-block-info? id-header-hash (- block-height u1)))))
        (mod (+ 
            block-height
            (len block-hash)
            (var-get raffle-id)
        ) max-val)
    )
)

(define-private (get-winner-from-list (participant-list (list 100 principal)) (random-index uint))
    (element-at participant-list random-index)
)

(define-private (calculate-owner-fee (amount uint))
    (/ (* amount (var-get owner-fee-percentage)) u100)
)

(define-private (calculate-winner-prize (total-amount uint))
    (- total-amount (calculate-owner-fee total-amount))
)

;; Public functions
(define-public (start-new-raffle (new-entry-fee uint) (new-max-participants uint))
    (begin
        (asserts! (is-owner) ERR-OWNER-ONLY)
        (asserts! (not (var-get raffle-active)) ERR-RAFFLE-ACTIVE)
        (asserts! (> new-entry-fee u0) ERR-INVALID-AMOUNT)
        (asserts! (and (> new-max-participants u0) (<= new-max-participants u100)) ERR-INVALID-AMOUNT)
        
        (var-set raffle-id (+ (var-get raffle-id) u1))
        (var-set entry-fee new-entry-fee)
        (var-set max-participants new-max-participants)
        (var-set raffle-active true)
        (var-set winner none)
        (var-set total-prize u0)
        
        (map-set participants (var-get raffle-id) (list))
        (map-set participant-count (var-get raffle-id) u0)
        
        (ok (var-get raffle-id))
    )
)

(define-public (enter-raffle)
    (let (
        (current-raffle-id (var-get raffle-id))
        (current-participants (default-to (list) (map-get? participants current-raffle-id)))
        (current-count (default-to u0 (map-get? participant-count current-raffle-id)))
        (fee (var-get entry-fee))
    )
        (asserts! (var-get raffle-active) ERR-RAFFLE-CLOSED)
        (asserts! (is-none (map-get? user-entries tx-sender)) ERR-ALREADY-ENTERED)
        (asserts! (< current-count (var-get max-participants)) ERR-RAFFLE-CLOSED)
        
        ;; Transfer entry fee to contract
        (match (stx-transfer? fee tx-sender (as-contract tx-sender))
            success (begin
                ;; Add participant to list
                (map-set participants current-raffle-id 
                    (add-participant-to-list current-participants tx-sender))
                (map-set participant-count current-raffle-id (+ current-count u1))
                (map-set user-entries tx-sender current-raffle-id)
                (var-set total-prize (+ (var-get total-prize) fee))
                
                (ok true)
            )
            error ERR-TRANSFER-FAILED
        )
    )
)

(define-public (draw-winner)
    (let (
        (current-raffle-id (var-get raffle-id))
        (participant-list (default-to (list) (map-get? participants current-raffle-id)))
        (participant-count-val (default-to u0 (map-get? participant-count current-raffle-id)))
        (total-amount (var-get total-prize))
        (owner-fee (calculate-owner-fee total-amount))
        (winner-prize (calculate-winner-prize total-amount))
    )
        (asserts! (is-owner) ERR-OWNER-ONLY)
        (asserts! (var-get raffle-active) ERR-RAFFLE-CLOSED)
        (asserts! (> participant-count-val u0) ERR-NO-PARTICIPANTS)
        (asserts! (is-none (var-get winner)) ERR-ALREADY-DRAWN)
        
        (let (
            (random-index (generate-random-index participant-count-val))
            (selected-winner (unwrap! (get-winner-from-list participant-list random-index) ERR-NOT-FOUND))
        )
            ;; Set winner
            (var-set winner (some selected-winner))
            (var-set raffle-active false)
            
            ;; Record raffle history
            (map-set raffle-history current-raffle-id {
                winner: (some selected-winner),
                prize: winner-prize,
                participants: participant-count-val,
                entry-fee: (var-get entry-fee),
                timestamp: block-height
            })
            
            ;; Transfer prize to winner
            (try! (as-contract (stx-transfer? winner-prize tx-sender selected-winner)))
            
            ;; Transfer owner fee
            (try! (as-contract (stx-transfer? owner-fee tx-sender CONTRACT-OWNER)))
            
            ;; Clear user entries for next raffle - properly handle fold response
            (try! (fold clear-user-entry participant-list (ok true)))
            (ok selected-winner)
        )
    )
)

(define-public (emergency-close-raffle)
    (begin
        (asserts! (is-owner) ERR-OWNER-ONLY)
        (asserts! (var-get raffle-active) ERR-RAFFLE-CLOSED)
        
        (var-set raffle-active false)
        (var-set winner none)
        
        (ok true)
    )
)

(define-public (refund-participants)
    (let (
        (current-raffle-id (var-get raffle-id))
        (participant-list (default-to (list) (map-get? participants current-raffle-id)))
        (refund-amount (var-get entry-fee))
    )
        (asserts! (is-owner) ERR-OWNER-ONLY)
        (asserts! (not (var-get raffle-active)) ERR-RAFFLE-ACTIVE)
        (asserts! (is-none (var-get winner)) ERR-ALREADY-DRAWN)
        
        ;; Refund all participants
        (fold refund-participant participant-list (ok true))
    )
)

(define-private (refund-participant (participant principal) (previous-result (response bool uint)))
    (match previous-result
        success (match (as-contract (stx-transfer? (var-get entry-fee) tx-sender participant))
            refund-success (begin
                (map-delete user-entries participant)
                (ok true)
            )
            refund-error (err refund-error)
        )
        error (err error)
    )
)

(define-public (update-owner-fee (new-fee-percentage uint))
    (begin
        (asserts! (is-owner) ERR-OWNER-ONLY)
        (asserts! (<= new-fee-percentage u20) ERR-INVALID-AMOUNT) ;; Max 20% fee
        
        (var-set owner-fee-percentage new-fee-percentage)
        (ok true)
    )
)

;; Helper function for clearing user entries
(define-private (clear-user-entry (participant principal) (previous-result (response bool uint)))
    (match previous-result
        success (begin
            (map-delete user-entries participant)
            (ok true)
        )
        error (err error)
    )
)

;; Initialize contract
(begin
    (var-set raffle-id u0)
    (var-set raffle-active false)
)
