;;; ~/.config/nyxt/config.lisp — Nyxt's one config file. Yours to hack.
;;;
;;; This is a SEED: copied here ONCE on first activation, copy-if-absent
;;; (tmpfiles C+ on NixOS, an activation script on darwin).
;;; Edit THIS file (or nyxt --remote -e '...' live); the seed in pantelleria
;;; never re-copies over your changes.
;;;
;;; First form loads the pantelleria base — read-only, repoints at every
;;; activation. Via /etc/static because the Linux AppImage's FHS sandbox
;;; only exposes an allowlist of /etc entries: /etc/nyxt is not on it,
;;; /etc/static is (nix-darwin uses /etc/static too). Anything below runs
;;; AFTER the base and overrides it. To make a hack permanent: move it
;;; into modules/features/nyxt/config.lisp, rebuild, delete it from below.

(load "/etc/static/nyxt/config.lisp")

;; ── hacks below this line ────────────────────────────────────