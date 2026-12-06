(defpackage :clide/scheme/lexicon
  (:use :cl)
  (:export #:lambda-word-p
           #:constant-word-p
           #:type-word-p
           #:special-word-p)
  (:documentation "The plain words of Scheme, Guile and Guix, for the
highlighting: what a symbol is by its spelling.  What forms mean is in
forms.lisp."))

(in-package :clide/scheme/lexicon)


;;; Code:

(defparameter *lambda-words*
  '("#:optional" "#:key" "#:rest" "#:allow-other-keys" "#!optional"
    "#!key" "#!rest")
  "The words of a lambda list that are no parameter, lower case.")

(defparameter *constants*
  '("#t" "#f" "#true" "#false" "#nil" "#!eof" "#!default")
  "The constants that spelling alone makes, lower case.")

(defparameter *special-words*
  '("else" "=>")
  "The words of cond and case that are no calls, lower case.")

(defun lambda-word-p (lower)
  "True when LOWER, lower case, is a word of a lambda list, as #:key."
  (and (member lower *lambda-words* :test #'string=) t))

(defun constant-word-p (lower)
  "True when LOWER, lower case, is a constant, as #t."
  (and (member lower *constants* :test #'string=) t))

(defun special-word-p (lower)
  "True when LOWER, lower case, is else or =>."
  (and (member lower *special-words* :test #'string=) t))

(defun type-word-p (lower)
  "True when LOWER is written <name>, as GOOPS and records write types."
  (let ((n (length lower)))
    (and (> n 2)
         (char= (char lower 0) #\<)
         (char= (char lower (1- n)) #\>))))
