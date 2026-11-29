(defpackage :clide/lib/lexicon
  (:use :cl)
  (:export #:special-form-name-p
           #:standard-macro-p
           #:definer-kind
           #:lambda-keyword-p
           #:loop-keyword-p
           #:strip-package)
  (:documentation "What the standard says about Lisp names, for the
highlighting: which are special operators or standard macros, which
begin a definition and what they define."))

(in-package :clide/lib/lexicon)


;;; Code:
;;;
;;; The lists are those of the TextMate grammar, so that the reader's
;;; colours cover what the grammar's do.

(defparameter *special-forms*
  '("block" "catch" "eval-when" "flet" "function" "go" "if"
    "labels" "lambda" "let" "let*" "load-time-value" "locally"
    "macrolet" "multiple-value-call" "multiple-value-prog1"
    "progn" "progv" "quote" "return-from" "setq"
    "symbol-macrolet" "tagbody" "the" "throw" "unwind-protect")
  "Special operators and control forms.")

(defparameter *standard-macros*
  '("and" "assert" "case" "ccase" "check-type" "cond" "ctypecase"
    "declaim" "in-package" "declare" "destructuring-bind" "do"
    "do*" "do-all-symbols" "do-external-symbols" "do-symbols"
    "dolist" "dotimes" "ecase" "error" "etypecase"
    "handler-bind" "handler-case" "ignore-errors" "loop" "or"
    "multiple-value-bind" "multiple-value-list"
    "multiple-value-setq" "nth-value" "otherwise" "pop" "prog"
    "prog1" "prog2" "prog*" "push" "pushnew" "restart-bind"
    "restart-case" "return" "setf" "signal" "typecase"
    "unless" "warn" "when" "while" "with-accessors"
    "with-condition-restarts" "with-open-file"
    "with-open-stream" "with-output-to-string"
    "with-input-from-string" "with-slots"
    "with-standard-io-syntax" "with-simple-restart"
    "with-compilation-unit" "with-package-iterator"
    "with-hash-table-iterator" "incf" "decf"
    "define-symbol-macro" "ignore" "ignorable"
    "dynamic-extent" "inline" "notinline" "optimize" "special"
    "type" "ftype")
  "Standard macros and declaration identifiers.")

(defparameter *definers*
  (let ((table (make-hash-table :test 'equal)))
    (loop :for (kind . names)
            :in '((:function "defun" "defmacro" "defgeneric" "defmethod"
                   "define-compiler-macro" "define-modify-macro" "defsetf"
                   "define-setf-expander" "define-method-combination")
                  (:variable "defvar" "defparameter" "defconstant"
                   "define-symbol-macro")
                  (:type "defclass" "defstruct" "define-condition"
                   "deftype" "defsystem")
                  (:package "defpackage" "define-package"))
          :do (dolist (name names)
                (setf (gethash name table) kind)))
    table)
  "What each definition form defines: :function, :variable, :type or
:package, by the lower case name of the form.")

(defparameter *lambda-keywords*
  '("&optional" "&rest" "&key" "&body" "&aux" "&allow-other-keys"
    "&environment" "&whole" "&restart")
  "The lambda list keywords the grammar knows, lower case.")

(defparameter *loop-keywords*
  '("for" "as" "with" "in" "on" "across" "from" "downfrom" "upfrom" "to"
    "downto" "upto" "below" "above" "by" "being" "the" "each" "of" "using"
    "hash-key" "hash-keys" "hash-value" "hash-values" "symbol" "symbols"
    "present-symbol" "present-symbols" "external-symbol" "external-symbols"
    "repeat" "while" "until" "always" "never" "thereis" "do" "doing"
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

(defun special-form-name-p (name)
  "True when NAME is a special operator or control form."
  (member-name-p name *special-forms*))

(defun standard-macro-p (name)
  "True when NAME is a standard macro the grammar colours."
  (member-name-p name *standard-macros*))

(defun definer-kind (name)
  "Return what the definition form NAME defines, or NIL when it is none.
Any name beginning with define- defines a :type, as in the grammar."
  (let ((lower (string-downcase (strip-package name))))
    (or (values (gethash lower *definers*))
        (and (> (length lower) 7)
             (string= "define-" lower :end2 7)
             (every (lambda (char)
                      (or (alphanumericp char) (char= char #\-)))
                    lower)
             :type))))

(defun lambda-keyword-p (name)
  "True when NAME is a lambda list keyword such as &key."
  (member-name-p name *lambda-keywords*))

(defun loop-keyword-p (name)
  "True when NAME is a word of the loop macro's own language."
  (member-name-p name *loop-keywords*))
