(defpackage :clide/tests/reader/document
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:reader-suite)
  (:import-from :clide/reader/document
                #:document-symbols)
  (:documentation "Document symbols."))

(in-package :clide/tests/reader/document)


;;; Code:

(in-suite reader-suite)

;;; Document symbols

(defun symbol-names (text &rest keys)
  "Return the names of the symbols of TEXT, as DOCUMENT-SYMBOLS finds them."
  (mapcar #'first (apply #'document-symbols text keys)))

(test document-symbols-leave-out-strings-and-comments
  "Words of strings, comments and numbers are no symbols."
  (is (equal '("defun" "greet" "name" "format")
             (symbol-names
              (format nil "; talks about locutus~%~
                           (defun greet (name) \"hello locutus\" ~
                           (format t 12 name))")))))

(test document-symbols-kinds-and-counts
  "A definition gives its name a kind; uses are counted."
  (let ((symbols (document-symbols
                  "(defun foo (xs) (foo xs :key)) (defclass point ())")))
    (is (equal '("foo" "function" 2) (assoc "foo" symbols :test #'string=)))
    (is (equal "class" (second (assoc "point" symbols :test #'string=))))
    (is (equal "keyword" (second (assoc ":key" symbols :test #'string=))))
    (is (equal "symbol" (second (assoc "xs" symbols :test #'string=))))))

(test document-symbols-struct-name-in-a-list
  "A defstruct named as a list defines the first symbol of that list."
  (let ((symbols (document-symbols "(defstruct (point (:include base)) x1)")))
    (is (equal "class" (second (assoc "point" symbols :test #'string=))))
    (is (equal 1 (third (assoc "point" symbols :test #'string=))))))

(test document-symbols-follow-features
  "The branch a feature expression rejects adds no symbols, and the
expression itself is no symbol."
  (is (equal '("yes-form")
             (symbol-names "#+sbcl yes-form #-sbcl no-form"
                           :features '(:sbcl))))
  (is (equal '("no-form")
             (symbol-names "#+sbcl yes-form #-sbcl no-form"
                           :features '(:ccl)))))

(test document-symbols-incomplete-text
  "Text cut off mid-form still gives its symbols."
  (is (equal '("defun" "foo" "bar" "baz")
             (symbol-names "(defun foo (bar) (baz"))))

(test document-symbols-spelling
  "A symbol keeps its first spelling, and #: is not part of it."
  (is (equal '("Foo" "bar")
             (symbol-names "(Foo FOO foo #:bar)"))))
