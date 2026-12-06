(defpackage :clide/tests/scheme/reader
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:scheme-suite)
  (:import-from :clide/scheme/reader
                #:scan
                #:number-text-p)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-children
                #:node-detail
                #:problem-kind)
  (:documentation "The Scheme scanner."))

(in-package :clide/tests/scheme/reader)


;;; Code:

(in-suite scheme-suite)

(defun shape (text)
  "Return the kinds of the top-level nodes of TEXT, and the kinds of the
problems, as two values."
  (multiple-value-bind (nodes problems) (scan text)
    (values (mapcar #'node-kind nodes) (mapcar #'problem-kind problems))))

(test scheme-reader-atoms
  "Numbers, symbols, keywords, characters and strings are told apart."
  (is (equal '(:number :number :number :number :number)
             (shape "42 -1.5 1/2 #xff +inf.0")))
  (is (equal '(:symbol :symbol :symbol :symbol :symbol)
             (shape "+ - ... 1+ #true")))
  (is (equal '(:keyword :symbol :symbol)
             (shape "#:key #!optional |a b|")))
  (is (equal '(:character :character :string)
             (shape "#\\( #\\space \"a \\\" b\""))))

(test scheme-reader-containers
  "A list is round or square, and a vector or bytevector is a vector."
  (is (equal '(:list :list :vector :vector)
             (shape "(a) [b] #(1 2) #u8(1 2)")))
  (multiple-value-bind (nodes) (scan "[a (b)]")
    (is (equal '(:symbol :list)
               (mapcar #'node-kind (node-children (first nodes)))))))

(test scheme-reader-quotes
  "A prefix and the form after it are one node, the prefix its detail."
  (multiple-value-bind (nodes) (scan "'a `(b ,c ,@d) #~(e #$f #$@g)")
    (is (equal '(:quote :quote :quote) (mapcar #'node-kind nodes)))
    (is (equal '("'" "`" "#~") (mapcar #'node-detail nodes))))
  (multiple-value-bind (nodes) (scan "#'a #`b #,c #+d")
    (is (equal '("#'" "#`" "#," "#+") (mapcar #'node-detail nodes)))))

(test scheme-reader-comments
  "Comments are skipped nodes, #; with the form it removes."
  (multiple-value-bind (nodes) (scan "; a
#| b #| c |# d |# #;(x y) z #!/bin/guile !#")
    (is (equal '(:skipped :skipped :skipped :symbol :skipped)
               (mapcar #'node-kind nodes)))
    (is (equal '(:line-comment :block-comment :datum-comment nil
                 :block-comment)
               (mapcar #'node-detail nodes)))
    (is (equal "#;(x y)" (subseq "; a
#| b #| c |# d |# #;(x y) z #!/bin/guile !#"
                                 (node-start (third nodes))
                                 (node-end (third nodes)))))))

(test scheme-reader-directives
  "#!optional is a symbol and #! up to !# a comment."
  (is (equal '(:symbol :symbol) (shape "#!optional #!rest")))
  (is (equal '(:skipped) (shape "#! script !#"))))

(test scheme-reader-problems
  "Text that breaks off is read, with a problem."
  (is (equal '((:list) (:unterminated-list :unterminated-list))
             (multiple-value-list (shape "(a (b"))))
  (is (equal '((:string) (:unterminated-string))
             (multiple-value-list (shape "\"abc"))))
  (is (equal '((:skipped) (:unterminated-comment))
             (multiple-value-list (shape "#| abc"))))
  (is (equal '((:list :skipped) (:mismatched-closer :unexpected-closer))
             (multiple-value-list (shape "(a ] )"))))
  (is (equal '((:quote) (:missing-form))
             (multiple-value-list (shape "'")))))

(test scheme-number-text
  "What is a number, and what only looks like one."
  (dolist (text '("0" "-12" "+.5" "1." "1e3" "1.5e-3" "#b101" "#e1.5"
                  "#x-FF" "1/3" "+nan.0"))
    (is (number-text-p text) "~a" text))
  (dolist (text '("+" "-" "..." "1+" "-x" "a1" "1/" "1e" "#x" "." "#t"))
    (is (not (number-text-p text)) "~a" text)))
