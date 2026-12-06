(defpackage :clide/elisp/lexicon
  (:use :cl)
  (:export #:lambda-word-p
           #:constant-word-p)
  (:documentation "The plain words of Emacs Lisp, for the highlighting:
what a symbol is by its spelling.  What forms mean is in forms.lisp."))

(in-package :clide/elisp/lexicon)


;;; Code:

(defparameter *lambda-words*
  '("&optional" "&rest" "&key" "&body" "&aux" "&allow-other-keys"
    "&context" "&environment" "&whole")
  "The words of a lambda list that are no parameter, lower case.")

(defparameter *constants* '("t" "nil")
  "The constants that spelling alone makes.")

(defun lambda-word-p (lower)
  "True when LOWER, lower case, is a word of a lambda list, as &rest."
  (and (member lower *lambda-words* :test #'string=) t))

(defun constant-word-p (lower)
  "True when LOWER, lower case, is t or nil."
  (and (member lower *constants* :test #'string=) t))
