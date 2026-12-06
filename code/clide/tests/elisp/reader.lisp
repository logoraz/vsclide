(defpackage :clide/tests/elisp/reader
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:elisp-suite)
  (:import-from :clide/elisp/reader
                #:scan
                #:number-text-p)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-detail
                #:problem-kind)
  (:documentation "The Emacs Lisp scanner."))

(in-package :clide/tests/elisp/reader)


;;; Code:

(in-suite elisp-suite)

(defun shape (text)
  "Return the kinds of the top-level nodes of TEXT, and the kinds of the
problems, as two values."
  (multiple-value-bind (nodes problems) (scan text)
    (values (mapcar #'node-kind nodes) (mapcar #'problem-kind problems))))

(test elisp-reader-atoms
  "Numbers, keywords, symbols, characters and strings are told apart."
  (is (equal '(:number :number :number :number :number)
             (shape "42 -1.5 #xff 1. 1e3")))
  (is (equal '(:symbol :symbol :symbol)
             (shape "foo-bar + 1+")))
  (is (equal '(:keyword :symbol)
             (shape ":key :")))
  (is (equal '(:character :character :character :string)
             (shape "?a ?\\n ?\\C-x \"s\""))))

(test elisp-reader-numbers
  "The text of a number."
  (dolist (text '("1" "-2" "+3" "1." "1.5" ".5" "1e3" "1.5e-3" "#xFF"
                  "#o17" "#b101" "#24r1k" "1.0e+INF" "0.0e+NaN"))
    (is (number-text-p text) "~a" text))
  (dolist (text '("" "-" "." "e3" "1e" "#x" "#xg" "foo" "1+" "#'a"))
    (is (not (number-text-p text)) "~a" text)))

(test elisp-reader-characters
  "A ? literal reads as one character, escapes included."
  (flet ((extent (text)
           (let ((node (first (scan text))))
             (list (node-kind node) (node-end node)))))
    (is (equal '(:character 2) (extent "?a")))
    (is (equal '(:character 3) (extent "?\\n")))
    (is (equal '(:character 5) (extent "?\\C-a")))
    (is (equal '(:character 8) (extent "?\\M-\\C-a")))
    (is (equal '(:character 4) (extent "?\\^a")))
    (is (equal '(:character 5) (extent "?\\x41")))
    (is (equal '(:character 5) (extent "?\\101")))
    (is (equal '(:character 12) (extent "?\\N{LATIN A}")))
    (is (equal '(:character 3) (extent "?\\(")))
    (is (equal '(:character 2) (extent "?(")))))

(test elisp-reader-containers
  "Lists, vectors and records nest, and quotes hold the form after them."
  (is (equal '(:list :vector :vector) (shape "(a) [b] #s(c d)")))
  (is (equal '(:quote :quote :quote :quote)
             (shape "'a `b ,c ,@d")))
  (is (equal '(:quote) (shape "#'foo")))
  (let ((node (first (scan "#'foo"))))
    (is (equal "#'" (node-detail node)))))

(test elisp-reader-comments
  "A ; comment ends at its line; #! counts only at the very start."
  (is (equal '(:skipped :symbol) (shape "; c
a")))
  (is (equal '(:skipped :symbol) (shape "#!/bin/emacs
a")))
  (is (equal '(:symbol :symbol)
             (shape "a #!b"))))

(test elisp-reader-problems
  "Broken text is nodes and problems, not errors."
  (is (equal '(:unterminated-list :unterminated-list)
             (nth-value 1 (shape "(a (b"))))
  (is (equal '(:unterminated-string) (nth-value 1 (shape "\"abc"))))
  (is (equal '(:mismatched-closer) (nth-value 1 (shape "(a]"))))
  (is (equal '(:unexpected-closer) (nth-value 1 (shape "a)"))))
  (is (equal '(:missing-form) (nth-value 1 (shape "'"))))
  (is (= 2 (node-start (second (scan "a b"))))))
