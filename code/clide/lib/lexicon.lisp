(defpackage :clide/lib/lexicon
  (:use :cl)
  (:export #:lambda-keyword-p
           #:loop-keyword-p
           #:strip-package)
  (:documentation "The words of Lisp's own languages, for the highlighting:
lambda list keywords and the words of the loop macro.  What forms mean
is in forms.lisp."))

(in-package :clide/lib/lexicon)


;;; Code:
;;;
;;; Plain words, not forms: what a symbol is by its spelling, as &key, or
;;; inside a loop.

(defparameter *lambda-keywords*
  '("&optional" "&rest" "&key" "&body" "&aux" "&allow-other-keys"
    "&environment" "&whole" "&restart")
  "The lambda list keywords the grammar knows, lower case.")

(defparameter *loop-keywords*
  '("for" "as" "with" "in" "on" "across" "from" "downfrom" "upfrom" "to"
    "downto" "upto" "below" "above" "by" "being" "the" "each" "of" "using"
    "hash-key" "hash-keys" "hash-value" "hash-values" "symbol" "symbols"
    "present-symbol" "present-symbols" "external-symbol" "external-symbols"
    "of-type" "repeat" "while" "until" "always" "never" "thereis" "do" "doing"
    "collect" "collecting" "append" "appending" "nconc" "nconcing"
    "count" "counting" "sum" "summing" "maximize" "maximizing" "minimize"
    "minimizing" "if" "when" "unless" "else" "end" "and" "return" "into"
    "initially" "finally" "named" "it" "=" "then")
  "The words of the loop macro's own language, lower case.")

(defun strip-package (name)
  "Return NAME without a package prefix, as in cl:loop, or as it is
when it has none.  A leading colon, #: or | is no prefix."
  (let ((colon (position #\: name :from-end t)))
    (if (and colon (plusp colon) (not (char= (char name 0) #\#))
             (not (char= (char name 0) #\|)))
        (subseq name (1+ colon))
        name)))

(defun member-name-p (name list)
  "True when NAME, any case and with any package prefix, is in LIST."
  (and (member (string-downcase (strip-package name)) list
               :test #'string=)
       t))

(defun lambda-keyword-p (name)
  "True when NAME is a lambda list keyword such as &key."
  (member-name-p name *lambda-keywords*))

(defun loop-keyword-p (name)
  "True when NAME is a word of the loop macro's own language."
  (member-name-p name *loop-keywords*))
