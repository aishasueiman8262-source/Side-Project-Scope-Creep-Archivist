;; mvp-vs-enterprise-drift-calibrator
;; Scores how a weekend hack becomes a microservices monolith

(define-constant ERR-NOT-OWNER (err u100))
(define-constant ERR-INVALID-ID (err u101))
(define-constant ERR-NOT-FOUND (err u104))

(define-data-var project-counter uint u0)

(define-map projects
  { id: uint }
  {
    owner: principal,
    title: (string-utf8 64),
    initial-complexity: uint,
    created-at: uint,
    feature-count: uint,
    total-complexity: uint
  })

(define-map features
  { project-id: uint, feature-id: uint }
  {
    description: (string-utf8 100),
    complexity: uint,
    added-at: uint
  })

(define-map feature-counts
  { project-id: uint }
  { count: uint })

;; Create new project
(define-public (create-project (title (string-utf8 64)) (initial-complexity uint))
  (let ((new-id (+ u1 (var-get project-counter))))
    (begin
      (map-set projects
        { id: new-id }
        {
          owner: tx-sender,
          title: title,
          initial-complexity: initial-complexity,
          created-at: stacks-block-height,
          feature-count: u0,
          total-complexity: u0
        })
      (map-set feature-counts { project-id: new-id } { count: u0 })
      (var-set project-counter new-id)
      (ok new-id))))

;; Add feature to project
(define-public (add-feature (project-id uint) (description (string-utf8 100)) (complexity uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID))
        (fc (default-to { count: u0 } (map-get? feature-counts { project-id: project-id })))
        (new-fid (+ u1 (get count fc))))
    (begin
      (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-OWNER)
      (map-set features
        { project-id: project-id, feature-id: new-fid }
        {
          description: description,
          complexity: complexity,
          added-at: stacks-block-height
        })
      (map-set projects
        { id: project-id }
        (merge project {
          feature-count: (+ u1 (get feature-count project)),
          total-complexity: (+ complexity (get total-complexity project))
        }))
      (map-set feature-counts { project-id: project-id } { count: new-fid })
      (ok new-fid))))

;; Read-only functions
(define-read-only (get-project (project-id uint))
  (map-get? projects { id: project-id }))

(define-read-only (get-feature (project-id uint) (feature-id uint))
  (map-get? features { project-id: project-id, feature-id: feature-id }))

(define-read-only (calc-growth-ratio (project-id uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
        (initial (get initial-complexity project))
        (total (get total-complexity project))
        (base (if (> initial u0) initial u1)))
    (ok (/ (* total u100) base))))

(define-read-only (calc-drift-score (project-id uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
        (fcount (get feature-count project))
        (growth (unwrap! (calc-growth-ratio project-id) ERR-NOT-FOUND)))
    (ok (+ (* fcount u10) growth))))

(define-read-only (classify-stage (project-id uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
        (fcount (get feature-count project))
        (total (get total-complexity project)))
    (ok
      (if (is-eq fcount u0)
        u0
        (if (and (< fcount u3) (< total u10))
          u1
          (if (and (< fcount u8) (< total u30))
            u2
            (if (and (< fcount u15) (< total u60))
              u3
              (if (and (< fcount u30) (< total u120))
                u4
                u5))))))))

(define-public (update-title (project-id uint) (title (string-utf8 64)))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID)))
    (begin
      (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-OWNER)
      (map-set projects { id: project-id } (merge project { title: title }))
      (ok true))))

(define-public (update-initial-complexity (project-id uint) (value uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-INVALID-ID)))
    (begin
      (asserts! (is-eq tx-sender (get owner project)) ERR-NOT-OWNER)
      (map-set projects { id: project-id } (merge project { initial-complexity: value }))
      (ok true))))

(define-read-only (get-project-summary (project-id uint))
  (let ((project (unwrap! (map-get? projects { id: project-id }) ERR-NOT-FOUND))
        (growth (unwrap! (calc-growth-ratio project-id) ERR-NOT-FOUND))
        (drift (unwrap! (calc-drift-score project-id) ERR-NOT-FOUND))
        (stage (unwrap! (classify-stage project-id) ERR-NOT-FOUND)))
    (ok {
      title: (get title project),
      owner: (get owner project),
      initial-complexity: (get initial-complexity project),
      feature-count: (get feature-count project),
      total-complexity: (get total-complexity project),
      growth-ratio: growth,
      drift-score: drift,
      stage: stage
    })))

(define-read-only (list-projects (start uint) (limit uint))
  (let ((counter (var-get project-counter))
        (end (if (> (+ start limit) counter) counter (+ start limit))))
    (ok { start: start, end: end, total: counter })))
