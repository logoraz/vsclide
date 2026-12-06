(defpackage :clide/tests/scheme/paredit
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:scheme-suite)
  (:import-from :clide/sexp/dialect
                #:find-dialect)
  (:import-from :clide/sexp/paredit
                #:paredit-edit
                #:apply-edits)
  (:documentation "Structural editing of Scheme."))

(in-package :clide/tests/scheme/paredit)


;;; Code:

(in-suite scheme-suite)

(defun edit (operation marked-text)
  "Do OPERATION on MARKED-TEXT, whose cursor is ^, written as Scheme.
Return the text after it with the cursor marked, or :REFUSED."
  (let* ((cursor (position #\^ marked-text))
         (text (remove #\^ marked-text)))
    (multiple-value-bind (edits selection reason)
        (paredit-edit text operation cursor cursor
                      :dialect (find-dialect "scheme"))
      (if reason
          :refused
          (let ((after (apply-edits text edits)))
            (concatenate 'string (subseq after 0 (first selection)) "^"
                         (subseq after (first selection))))))))

(defmacro is-edit (operation from to)
  "Check that OPERATION turns the marked text FROM into TO."
  `(is (equal ,to (edit ,operation ,from))))

(test scheme-paredit-brackets
  "Round and square lists are both containers."
  (is-edit "slurp-forward" "[a ^b] c" "[a ^b c]")
  (is-edit "slurp-forward" "(let ([a ^b] c) d)" "(let ([a ^b c]) d)")
  (is-edit "barf-forward" "(a [b ^c])" "(a [b] ^c)")
  (is-edit "raise" "(a [b ^c] d)" "(a ^c d)")
  (is-edit "forward-up" "(a [b ^c] d)" "(a [b c]^ d)"))

(test scheme-paredit-characters-and-comments
  "A character is one form, and a comment holds no brackets."
  (is-edit "forward-sexp" "(a ^#\\( b)" "(a #\\(^ b)")
  (is-edit "slurp-forward" "(a ^b) #;(x y) z" "(a ^b #;(x y) z)")
  (is-edit "forward-sexp" "(a ^#| ( |# b)" "(a #| ( |# b^)")
  (is-edit "forward-sexp" "(a ^#u8(1 2) b)" "(a #u8(1 2)^ b)")
  (is-edit "slurp-forward" "(a ^b" :refused))
