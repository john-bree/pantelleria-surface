;;;; Self-check for the blocklist fetch/parse/cache helpers in config.lisp.
;;;; Run: sbcl --script test-blocklist.lisp
;;;; No Nyxt needed: referenced nyxt symbols are read-stubs, dex/log are
;;;; stubbed via package nicknames, XDG_DATA_HOME points at a scratch dir.

(require :asdf)

(defpackage :stub (:use :cl) (:nicknames :dex :log) (:shadow #:get #:warn)
  (:export #:get #:warn #:*body* #:*error*))
(defpackage :nyxt-test (:use :cl))

(in-package :stub)
(defvar *body* nil)
(defvar *error* nil)
(defun get (url) (declare (ignore url)) (if *error* (error "stub offline") *body*))
(defun warn (&rest args) (declare (ignore args)))

(in-package :nyxt-test)

;; Read just the two helper defuns from the real config. read-from-string
;; reads ONE balanced form at :start, so the nyxt-qualified define-configuration
;; forms are never read. The helpers only reference cl/uiop/dex/log.
(defun eval-defun-at (text marker)
  (let ((start (search marker text)))
    (assert start () "marker not found in config.lisp: ~a" marker)
    (eval (read-from-string text nil nil :start start))))

(let ((text (uiop:read-file-string (merge-pathnames "config.lisp" *load-pathname*))))
  (eval-defun-at text "(defun parse-hosts-line")
  (eval-defun-at text "(defun blocklist-hosts"))

(let ((scratch (merge-pathnames "nyxt-blocklist-test/" (uiop:temporary-directory))))
  (setf (uiop:getenv "XDG_DATA_HOME") (namestring scratch))
  (unwind-protect
      (progn
        ;; Parsing: hosts-format lines only, comments and 127.0.0.1 ignored.
        (assert (string= (parse-hosts-line "0.0.0.0 ads.example") "ads.example"))
        (assert (string= (parse-hosts-line (format nil "  0.0.0.0 tab.example~c" #\Tab)) "tab.example"))
        (assert (string= (parse-hosts-line "0.0.0.0 c.example # comment") "c.example"))
        (assert (null (parse-hosts-line "# comment")))
        (assert (null (parse-hosts-line "127.0.0.1 localhost")))
        (assert (null (parse-hosts-line "")))
        (assert (null (parse-hosts-line "0.0.0.0 ")))
        ;; Fetch success: parsed hosts returned and cached.
        (setf stub:*body* (format nil "# header~%0.0.0.0 a.example~%127.0.0.1 b.example~%0.0.0.0 c.example~%")
              stub:*error* nil)
        (assert (equal (blocklist-hosts "http://stub/list" "test-list.txt")
                       '("a.example" "c.example")))
        (assert (probe-file (merge-pathnames "nyxt/test-list.txt" (uiop:xdg-data-home))))
        ;; Fetch failure: cache fallback, no error raised.
        (setf stub:*error* t)
        (assert (equal (blocklist-hosts "http://stub/list" "test-list.txt")
                       '("a.example" "c.example")))
        ;; Fetch failure with no cache: nil, still no error.
        (assert (null (blocklist-hosts "http://stub/list" "absent.txt"))))
    (ignore-errors (uiop:delete-directory-tree scratch :validate t))))

(format t "blocklist self-check OK~%")