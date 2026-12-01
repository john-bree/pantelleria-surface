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
(define-configuration context-buffer
  ((search-engines
    (list
     (make-instance 'search-engine
                    :shortcut "ddg"
                    :search-url "https://duckduckgo.com/?q=~a"
                    :fallback-url "https://duckduckgo.com/")
     (make-instance 'search-engine
                    :shortcut "g"
                    :search-url "https://google.com/search?q=~a"
                    :fallback-url "https://google.com/")
     (make-instance 'search-engine
                    :shortcut "aw"
                    :search-url "https://wiki.archlinux.org/index.php?search=~a"
                    :fallback-url "https://wiki.archlinux.org/")
     (make-instance 'search-engine
                    :shortcut "nix"
                    :search-url "https://search.nixos.org/packages?query=~a"
                    :fallback-url "https://search.nixos.org/packages")
     (make-instance 'search-engine
                    :shortcut "m"
                    :search-url "https://mynixos.com/search?q=~a"
                    :fallback-url "https://mynixos.com/")
     (make-instance 'search-engine
                    :shortcut "arxiv"
                    :search-url "https://arxiv.org/search/?query=~a&searchtype=all"
                    :fallback-url "https://arxiv.org/")
     (make-instance 'search-engine
                    :shortcut "gh"
                    :search-url "https://github.com/search?q=~a"
                    :fallback-url "https://github.com/")))))

;; ── Ad blocking & tracking ──────────────────────────────────
(define-configuration web-buffer
  ((default-modes
    (pushnew 'nyxt/mode/blocker:blocker-mode %slot-value%))))

(define-configuration web-buffer
  ((default-modes
    (pushnew 'nyxt/mode/reduce-tracking:reduce-tracking-mode %slot-value%))))
