(defpackage :clide/tests/elisp/paredit
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:elisp-suite)
  (:import-from :clide/sexp/dialect
                #:find-dialect)
  (:import-from :clide/sexp/paredit
                #:paredit-edit
                #:apply-edits)
  (:documentation "Structural editing of Emacs Lisp."))

(in-package :clide/tests/elisp/paredit)


;;; Code:

(in-suite elisp-suite)

(defun edit (operation marked-text)
  "Do OPERATION on MARKED-TEXT, whose cursor is ^, written as Emacs Lisp.
Return the text after it with the cursor marked, or :REFUSED."
  (let* ((cursor (position #\^ marked-text))
         (text (remove #\^ marked-text)))
    (multiple-value-bind (edits selection reason)
        (paredit-edit text operation cursor cursor
                      :dialect (find-dialect "emacs-lisp"))
      (if reason
          :refused
          (let ((after (apply-edits text edits)))
            (concatenate 'string (subseq after 0 (first selection)) "^"
                         (subseq after (first selection))))))))

(defmacro is-edit (operation from to)
  "Check that OPERATION turns the marked text FROM into TO."
  `(is (equal ,to (edit ,operation ,from))))

(test elisp-paredit-vectors
  "Square vectors and records are containers."
  (is-edit "slurp-forward" "[a ^b] c" "[a ^b c]")
  (is-edit "barf-forward" "(a [b ^c])" "(a [b] ^c)")
  (is-edit "raise" "(a [b ^c] d)" "(a ^c d)")
  (is-edit "slurp-forward" "(#s(a ^b) c)" "(#s(a ^b c))"))

(test elisp-paredit-characters-and-comments
  "A ?( is no opener, and a ; comment holds no structure."
  (is-edit "slurp-forward" "(a ^b) ?(" "(a ^b ?()")
  (is-edit "forward-up" "(a ?) ^b)" "(a ?) b)^")
  (is-edit "forward-up" "(a ^b ; )
c)" "(a b ; )
c)^"))
