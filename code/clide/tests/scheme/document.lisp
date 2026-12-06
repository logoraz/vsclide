(defpackage :clide/tests/scheme/document
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:scheme-suite)
  (:import-from :clide/sexp/dialect
                #:find-dialect)
  (:import-from :clide/sexp/document
                #:document-symbols)
  (:documentation "The symbols of a Scheme file."))

(in-package :clide/tests/scheme/document)


;;; Code:

(in-suite scheme-suite)

(defun kind-of (name symbols)
  "Return the kind that SYMBOLS, as DOCUMENT-SYMBOLS answers, gives NAME,
or NIL when it has none."
  (second (find name symbols :key #'first :test #'string=)))

(test scheme-document-symbols
  "A definition gives its name its kind, and comments give nothing."
  (let ((symbols (document-symbols
                  "(define (greet who) who)
(define-record-type point (make-point) point?)
; hidden
#;(skipped)
(define-syntax show 1)
(greet \"x\")"
                  :dialect (find-dialect "scheme"))))
    (is (equal "function" (kind-of "greet" symbols)))
    (is (= 2 (third (find "greet" symbols :key #'first :test #'string=))))
    (is (equal "class" (kind-of "point" symbols)))
    (is (equal "macro" (kind-of "show" symbols)))
    (is (null (kind-of "hidden" symbols)))
    (is (null (kind-of "skipped" symbols)))))
