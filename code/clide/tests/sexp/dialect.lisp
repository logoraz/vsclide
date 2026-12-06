(defpackage :clide/tests/sexp/dialect
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:sexp-suite)
  (:import-from :clide/sexp/dialect
                #:dialect
                #:dialect-name
                #:register-dialect
                #:find-dialect
                #:default-dialect
                #:scan-text)
  (:import-from :clide/sexp/node
                #:make-node)
  (:import-from :clide/sexp/tokens
                #:tokenize
                #:token-start
                #:token-end
                #:token-type)
  (:documentation "Dialects: how one is found, and that the walk needs
none in particular."))

(in-package :clide/tests/sexp/dialect)


;;; Code:

(in-suite sexp-suite)

(defclass plain-dialect (dialect) ()
  (:documentation "A dialect with a table of no forms."))

(defmethod scan-text ((dialect plain-dialect) text &key features)
  "Answer the nodes of the text (foo 1), which is the only one."
  (declare (ignore features))
  (assert (string= text "(foo 1)"))
  (values (list (make-node :list 0 7
                           (list (make-node :symbol 1 4 '() nil)
                                 (make-node :number 5 6 '() nil))
                           nil))
          '()))

(test dialect-find
  "A dialect is found by the language id of the editor."
  (let ((found (find-dialect "commonlisp")))
    (is (string= "Common Lisp" (dialect-name found)))
    (is (eq found (default-dialect)))
    (is (null (find-dialect "no-such-language")))))

(test dialect-register
  "A dialect registered again by its name replaces the one before."
  (let ((first (make-instance 'plain-dialect :name "Plain"
                                             :language-ids '("plain")))
        (second (make-instance 'plain-dialect :name "Plain"
                                              :language-ids '("plain"))))
    (register-dialect first)
    (is (eq first (find-dialect "plain")))
    (register-dialect second)
    (is (eq second (find-dialect "plain")))
    (is (not (eq second (default-dialect))))))

(test dialect-tokens-without-common-lisp
  "The walk of a dialect that adds nothing: a call and a number."
  (let ((text "(foo 1)")
        (plain (make-instance 'plain-dialect :name "Plain"
                                             :language-ids '("plain"))))
    (is (equal '(("functionCall" . "foo") ("number" . "1"))
               (mapcar (lambda (token)
                         (cons (token-type token)
                               (subseq text (token-start token)
                                       (token-end token))))
                       (tokenize text :dialect plain))))))
