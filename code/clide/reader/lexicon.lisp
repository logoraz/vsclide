(defpackage :clide/reader/lexicon
  (:use :cl)
  (:export #:lambda-keyword-p
           #:loop-keyword-p
           #:standard-type-p
           #:strip-package)
  (:documentation "The words of Lisp's own languages, for the highlighting:
lambda list keywords, the words of the loop macro and the types the
standard defines.  What forms mean is in forms.lisp."))

(in-package :clide/reader/lexicon)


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

(defparameter *standard-types*
  '("arithmetic-error" "array" "atom" "base-char" "base-string" "bignum"
    "bit" "bit-vector" "boolean" "broadcast-stream" "built-in-class"
    "cell-error" "character" "class" "compiled-function" "complex"
    "concatenated-stream" "condition" "control-error" "division-by-zero"
    "double-float" "echo-stream" "end-of-file" "error" "extended-char"
    "file-error" "file-stream" "fixnum" "float" "floating-point-inexact"
    "floating-point-invalid-operation" "floating-point-overflow"
    "floating-point-underflow" "function" "generic-function" "hash-table"
    "integer" "keyword" "list" "logical-pathname" "long-float" "method"
    "method-combination" "null" "number" "package" "package-error"
    "parse-error" "pathname" "print-not-readable" "program-error"
    "random-state" "ratio" "rational" "reader-error" "readtable" "real"
    "restart" "sequence" "serious-condition" "short-float" "signed-byte"
    "simple-array" "simple-base-string" "simple-bit-vector"
    "simple-condition" "simple-error" "simple-string" "simple-type-error"
    "simple-vector" "simple-warning" "single-float" "standard-char"
    "standard-class" "standard-generic-function" "standard-method"
    "standard-object" "storage-condition" "stream" "stream-error" "string"
    "string-stream" "structure-class" "structure-object" "style-warning"
    "symbol" "synonym-stream" "two-way-stream" "type-error"
    "unbound-slot" "unbound-variable" "undefined-function" "unsigned-byte"
    "vector" "warning"
    ;; Type specifiers that take arguments, as in (eql 1) or (or a b).
    "and" "eql" "member" "mod" "not" "or" "satisfies" "values")
  "The types, classes and type specifier operators the standard defines,
lower case.  The names t and nil are constants and are not here.")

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

(defun standard-type-p (name)
  "True when NAME is a type or class the standard defines, as error."
  (member-name-p name *standard-types*))

(defun loop-keyword-p (name)
  "True when NAME is a word of the loop macro's own language."
  (member-name-p name *loop-keywords*))
