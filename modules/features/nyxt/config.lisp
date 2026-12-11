;;; Nyxt configuration — vim keybindings, KeePassXC, search engines.
;;; Loaded from ~/.config/nyxt/config.lisp

(in-package #:nyxt-user)

;; ── Vi keybindings ──────────────────────────────────────────
;; Enable vi-normal-mode as default for all buffers.
;; j/k scroll, h/l history, d delete buffer, o/O open URL, etc.
;; Press 'i' for insert mode, Escape back to normal mode.

(define-configuration input-buffer
  ((default-modes (pushnew 'nyxt/mode/vi:vi-normal-mode %slot-value%))))

(define-configuration prompt-buffer
  ((default-modes (pushnew 'nyxt/mode/vi:vi-insert-mode %slot-value%))))

;; ── Custom vi-normal bindings ───────────────────────────────
;; Extend base-mode with additional vim-style bindings. Bind only keys
;; base-mode leaves free: rebinding a built-in (o, O, y u) warns at startup
;; and kills Nyxt when it fires inside a navigation-policy decision.
(define-configuration base-mode
  ((keyscheme-map
    (define-keyscheme-map
     "my-base" (list :import %slot-value%)
     nyxt/keyscheme:vi-normal
     (list
      ;; Buffer navigation
      "g g" 'nyxt:switch-buffer
      "g t" 'nyxt:make-window
      ;; Tab/buffer management
      "x" 'nyxt:delete-current-buffer
      ;; Search
      "/" 'nyxt/mode/search-buffer:search-buffer
      ;; Passwords — keepassxc-cli vault access (see password-mode config below)
      "y p" 'nyxt/mode/password:copy-password
      "y U" 'nyxt/mode/password:copy-username
      ;; Bookmarks
      "m b" 'nyxt/mode/bookmark:bookmark-url
      "m l" 'nyxt/mode/bookmark:list-bookmarks
      ;; Hinting (vimium-style)
      "f" 'nyxt/mode/hint:follow-hint
      "F" 'nyxt/mode/hint:follow-hint-new-buffer)))))

;; ── KeePassXC integration ───────────────────────────────────
;; password-mode is default-on in every buffer. Its interface shells out
;; to keepassxc-cli against the synced vault (same path on every peer per
;; keepass.nix). The master password is prompted once per Nyxt session
;; (answer "no" to the key-file/Yubikey confirms, then unlock; it is held
;; in memory and piped to the CLI on stdin). Entry lookup matches entry
;; title/path — the prompt is pre-filled with the buffer's domain — so
;; this is a clipboard workflow, not in-page form filling. Clipboard is
;; cleared by `keepassxc-cli clip` after its own timeout.
(define-configuration nyxt/mode/password:password-mode
  ((nyxt/mode/password:password-interface
    (make-instance 'password:keepassxc-interface
                   :password-file "/var/lib/syncthing/kp-vault/keepass.kdbx"))))

;; ── Search engines ──────────────────────────────────────────
;; 5.x slots: name/shortcut/control-url (a ~a format string); there is no
;; fallback-url any more.
(define-configuration context-buffer
  ((search-engines
    (list
     (make-instance 'search-engine
                    :name "DuckDuckGo"
                    :shortcut "ddg"
                    :control-url "https://duckduckgo.com/?q=~a")
     (make-instance 'search-engine
                    :name "Google"
                    :shortcut "g"
                    :control-url "https://google.com/search?q=~a")
     (make-instance 'search-engine
                    :name "Arch Wiki"
                    :shortcut "aw"
                    :control-url "https://wiki.archlinux.org/index.php?search=~a")
     (make-instance 'search-engine
                    :name "NixOS Packages"
                    :shortcut "nix"
                    :control-url "https://search.nixos.org/packages?query=~a")
     (make-instance 'search-engine
                    :name "MyNixOS"
                    :shortcut "m"
                    :control-url "https://mynixos.com/search?q=~a")
     (make-instance 'search-engine
                    :name "arXiv"
                    :shortcut "arxiv"
                    :control-url "https://arxiv.org/search/?query=~a&searchtype=all")
     (make-instance 'search-engine
                    :name "GitHub"
                    :shortcut "gh"
                    :control-url "https://github.com/search?q=~a")))))

;; ── Ad blocking ─────────────────────────────────────────────
;; 5.x blocker-mode matches whole hostnames exactly against a plain `hosts'
;; list — the downloadable-hostlist machinery is gone, so the config fetches
;; hosts-format lists itself ("0.0.0.0 host" lines only), once per session.
;; Parsed hosts are cached under the data directory; a fetch failure falls
;; back to that cache and is logged, never raised — a config-load error
;; would kill startup. Request-level blocking only, no cosmetic filtering.
(defun parse-hosts-line (line)
  "The host of a hosts-format line (\"0.0.0.0 host\"), or nil."
  (let ((trimmed (string-trim '(#\Space #\Tab) line)))
    (when (and (> (length trimmed) 8)
               (string= trimmed "0.0.0.0 " :end1 8))
      (let* ((rest (subseq trimmed 8))
             (end (position-if (lambda (c) (or (char= c #\Space) (char= c #\Tab) (char= c #\#)))
                               rest))
             (host (subseq rest 0 end)))
        (unless (zerop (length host))
          host)))))

(defun blocklist-hosts (url cache-name)
  "Hosts parsed from URL's hosts-format list; on fetch failure, the cache."
  (let* ((cache (merge-pathnames cache-name (uiop:xdg-data-home "nyxt/")))
         (body (handler-case (dex:get url)
                 (error (c)
                   (log:warn "Blocklist fetch failed (~a): ~a" url c)
                   nil))))
    (if body
        (let ((hosts (loop for line in (uiop:slurp-stream-lines
                                        (make-string-input-stream body))
                           for host = (parse-hosts-line line)
                           when host collect host)))
          (ignore-errors
            (ensure-directories-exist cache)
            (with-open-file (s cache :direction :output :if-exists :supersede)
              (dolist (h hosts) (write-line h s))))
          hosts)
        (ignore-errors (uiop:read-file-lines cache)))))

(define-configuration nyxt/mode/blocker:blocker-mode
  ((nyxt/mode/blocker:hosts
    (append
     (blocklist-hosts "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
                      "hostlist-stevenblack.txt")
     (blocklist-hosts "https://blocklistproject.github.io/Lists/ads.txt"
                      "hostlist-blocklistproject-ads.txt")
     (blocklist-hosts "https://blocklistproject.github.io/Lists/tracking.txt"
                      "hostlist-blocklistproject-tracking.txt")))))

(define-configuration web-buffer
  ((default-modes
    (pushnew 'nyxt/mode/blocker:blocker-mode %slot-value%))))

;; ── Bookmarks: live file in the Syncthing "bookmarks" share ──
;; Point Nyxt's bookmarks file at /var/lib/syncthing/bookmarks so every
;; save syncs to the phones automatically. Absolute base-path bypasses
;; the usual nyxt/ XDG-data prefix (nfiles maybe-xdg + path-join keep an
;; absolute path as-is); the .lisp extension is still appended.
;; Single writer: only Nyxt on jehoel writes this file. Phone->desktop
;; and desktop->phone HTML conversion is ~/.local/bin/nyxt-bookmarks.
(define-configuration nyxt/mode/bookmark:bookmark-mode
  ((bookmarks-file (make-instance 'nyxt/mode/bookmark:bookmarks-file
                     :base-path #p"/var/lib/syncthing/bookmarks/bookmarks"))))
