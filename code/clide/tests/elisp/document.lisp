(defpackage :clide/tests/elisp/document
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:elisp-suite)
  (:import-from :clide/sexp/dialect
                #:find-dialect)
  (:import-from :clide/sexp/document
                #:document-symbols)
  (:documentation "The symbols of an Emacs Lisp file."))

(in-package :clide/tests/elisp/document)


;;; Code:

(in-suite elisp-suite)

(defun kind-of (name symbols)
  "Return the kind that SYMBOLS, as DOCUMENT-SYMBOLS answers, gives NAME,
or NIL when it has none."
  (second (find name symbols :key #'first :test #'string=)))

(test elisp-document-symbols
  "A definition gives its name its kind, and comments give nothing."
  (let ((symbols (document-symbols
                  "(defun greet (who) who)
(defmacro show (x) x)
(defvar level 1)
(defconst limit 2)
(cl-defstruct point x y)
; (defun hidden ())
(greet \"x\")"
                  :dialect (find-dialect "emacs-lisp"))))
    (is (equal "function" (kind-of "greet" symbols)))
    (is (equal "macro" (kind-of "show" symbols)))
    (is (equal "variable" (kind-of "level" symbols)))
    (is (equal "constant" (kind-of "limit" symbols)))
    (is (equal "class" (kind-of "point" symbols)))
    (is (null (kind-of "hidden" symbols)))))

(test elisp-document-language-ids
  "Both language ids find the dialect."
  (is (eq (find-dialect "emacs-lisp") (find-dialect "elisp"))))
