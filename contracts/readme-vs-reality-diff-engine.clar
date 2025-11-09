;; readme-vs-reality-diff-engine
;; Compares inspirational READMEs to the single working script

(define-constant ERR-NOT-OWNER (err u200))
(define-constant ERR-INVALID-ID (err u201))
(define-constant ERR-PROMISE-NOT-FOUND (err u202))

(define-data-var project-counter uint u0)

(define-map projects
  { id: uint }
  {
    owner: principal,
    title: (string-utf8 64),
    created-at: uint,
    total-weight: uint,
    delivered-weight: uint
  })

(define-map promise-counts
  { project-id: uint }
  { count: uint })

(define-map promises
  { project-id: uint, promise-id: uint }
  {
    text: (string-utf8 140),
    weight: uint
  })

(define-map deliveries
  { project-id: uint, promise-id: uint }
  {
    delivered: bool,
    proof-hash: (buff 32),
    updated-at: uint
  })

;; Create new project
(define-public (create-project (title (string-utf8 64)))
  (let ((new-id (+ u1 (var-get project-counter))))
    (begin
      (map-set projects
        { id: new-id }
        {
          owner: tx-sender,
          title: title,
          created-at: stacks-block-height,
          total-weight: u0,
          delivered-weight: u0
        })
      (map-set promise-counts { project-id: new-id } { count: u0 })
      (var-set project-counter new-id)
      (ok new-id))))

;; Add promise to project
(define-public (add-promise (project-id uint) (text (string-utf8 140)) (weight uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID))
        (pc (default-to { count: u0 } (map-get? promise-counts { project-id: project-id })))
        (new-pid (+ u1 (get count pc))))
    (begin
      (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-OWNER)
      (map-set promises
        { project-id: project-id, promise-id: new-pid }
        {
          text: text,
          weight: weight
        })
      (map-set projects
        { id: project-id }
        (merge project {
          total-weight: (+ weight (get total-weight project))
        }))
      (map-set promise-counts { project-id: project-id } { count: new-pid })
      (ok new-pid))))

;; Update delivery status
(define-public (update-status (project-id uint) (promise-id uint) (delivered bool) (proof-hash (buff 32)))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID))
        (promise (unwrap! (map-get? promises { project-id: project-id, promise-id: promise-id }) ERR-PROMISE-NOT-FOUND))
        (prev-delivery (map-get? deliveries { project-id: project-id, promise-id: promise-id }))
        (weight (get weight promise))
        (was-delivered (if (is-some prev-delivery) (get delivered (unwrap-panic prev-delivery)) false)))
    (begin
      (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-OWNER)
      (map-set deliveries
        { project-id: project-id, promise-id: promise-id }
        {
          delivered: delivered,
          proof-hash: proof-hash,
          updated-at: stacks-block-height
        })
      (if (is-eq was-delivered delivered)
          (ok delivered)
          (if delivered
              (begin
                (map-set projects
                  { id: project-id }
                  (merge project {
                    delivered-weight: (+ weight (get delivered-weight project))
                  }))
                (ok delivered))
              (begin
                (map-set projects
                  { id: project-id }
                  (merge project {
                    delivered-weight: (if (>= (get delivered-weight project) weight)
                                        (- (get delivered-weight project) weight)
                                        u0)
                  }))
                (ok delivered)))))))

;; Read-only functions
(define-read-only (get-project (project-id uint))
  (map-get? projects { id: project-id }))

(define-read-only (get-promise (project-id uint) (promise-id uint))
  (map-get? promises { project-id: project-id, promise-id: promise-id }))

(define-read-only (get-delivery (project-id uint) (promise-id uint))
  (map-get? deliveries { project-id: project-id, promise-id: promise-id }))

(define-read-only (accuracy (project-id uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID))
        (tw (get total-weight project))
        (dw (get delivered-weight project)))
    (ok (if (is-eq tw u0) u100 (/ (* dw u100) tw)))))

(define-read-only (divergence (project-id uint))
  (let ((acc (unwrap! (accuracy project-id) ERR-INVALID-ID)))
    (ok (- u100 acc))))

(define-public (update-title (project-id uint) (title (string-utf8 64)))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID)))
    (begin
      (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-OWNER)
      (map-set projects { id: project-id } (merge project { title: title }))
      (ok true))))

(define-read-only (get-project-summary (project-id uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID))
        (acc (unwrap! (accuracy project-id) ERR-INVALID-ID))
        (div (unwrap! (divergence project-id) ERR-INVALID-ID))
        (pc (default-to { count: u0 } (map-get? promise-counts { project-id: project-id }))))
    (ok {
      title: (get title project),
      owner: (get owner project),
      total-weight: (get total-weight project),
      delivered-weight: (get delivered-weight project),
      accuracy: acc,
      divergence: div,
      promise-count: (get count pc)
    })))

(define-read-only (list-projects (start uint) (limit uint))
  (let ((counter (var-get project-counter))
        (end (if (> (+ start limit) counter) counter (+ start limit))))
    (ok { start: start, end: end, total: counter })))

(define-read-only (get-promise-with-delivery (project-id uint) (promise-id uint))
  (let ((promise (unwrap! (map-get? promises { project-id: project-id, promise-id: promise-id }) ERR-PROMISE-NOT-FOUND))
        (delivery (map-get? deliveries { project-id: project-id, promise-id: promise-id })))
    (ok {
      text: (get text promise),
      weight: (get weight promise),
      delivered: (if (is-some delivery) (get delivered (unwrap-panic delivery)) false),
      updated-at: (if (is-some delivery) (get updated-at (unwrap-panic delivery)) u0)
    })))
