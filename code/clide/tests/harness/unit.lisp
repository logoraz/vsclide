(defpackage :clide/tests/harness/unit
  (:use :cl :5am)
  (:import-from :flexi-streams
                #:make-in-memory-input-stream)
  (:import-from :clide/reader/tokens
                #:tokenize
                #:token-start
                #:token-end
                #:token-type)
  (:export #:octets-stream
           #:typed
           #:eval-in-user)
  (:documentation "Test fixtures."))

(in-package :clide/tests/harness/unit)


;;; Code:


(defun octets-stream (octets)
  "Return a binary input stream that reads OCTETS."
  (make-in-memory-input-stream octets))

;;; Tokens

(defun typed (text &rest keys)
  "Return the tokens of TEXT as a list of (type . source text)."
  (mapcar (lambda (token)
            (cons (token-type token)
                  (subseq text (token-start token) (token-end token))))
          (apply #'tokenize text keys)))

(defun eval-in-user (text)
  "Evaluate the form in TEXT in the package of the user's config."
  (let ((*package* (find-package :clide-user)))
    (eval (read-from-string text))))
