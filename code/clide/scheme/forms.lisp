(defpackage :clide/scheme/forms
  (:use :cl)
  (:import-from :clide/sexp/forms
                #:make-forms-table
                #:add-forms)
  (:export #:*forms*)
  (:documentation "What each form of Scheme does, for the highlighting:
the reports, Guile and Guix.

Names and nothing else, as clide/reader/forms is for Common Lisp.  The
roles and shapes are those of sexp/forms.lisp, and the shapes that only
Scheme has, as :named-let, :record and :modules, are walked in
scheme.lisp."))

(in-package :clide/scheme/forms)


;;; Code:

(defvar *forms* (make-forms-table)
  "The forms of Scheme, by name.")

(defun define-forms (role names &rest keys)
  "Say that each of NAMES is a form of ROLE, with the KEYS of ADD-FORMS."
  (apply #'add-forms *forms* role names keys))


;;; Definitions

(define-forms :definer '("define" "define*" "define-public" "define*-public"
                         "define-inlinable" "define-once" "define-macro")
  :kind :function :shape :define)

(define-forms :definer '("define-method")
  :kind :function :shape :define-method)

(define-forms :definer '("define-syntax" "define-generic")
  :kind :function :shape :code)

(define-forms :definer '("define-syntax-rule")
  :kind :function :shape :syntax-rule)

(define-forms :definer '("define-record-type" "define-immutable-record-type")
  :kind :type :shape :record)

(define-forms :definer '("define-class" "define-record-type*"
                         "define-configuration")
  :kind :type :shape :data)

(define-forms :definer '("define-module")
  :kind :package :shape :module)


;;; Binding forms

(define-forms :binder '("let") :shape :named-let)
(define-forms :binder '("let*" "letrec" "letrec*" "match-let" "match-let*")
  :shape :let)
(define-forms :binder '("let-values" "let*-values") :shape :let-values)
(define-forms :binder '("receive") :shape :values)
(define-forms :binder '("do") :shape :do)
(define-forms :binder '("guard") :shape :simple)
(define-forms :binder '("lambda" "lambda*") :shape :lambda)
(define-forms :binder '("case-lambda" "case-lambda*") :shape :case-lambda)
(define-forms :binder '("syntax-rules") :shape :rules)
(define-forms :binder '("match") :shape :match)
(define-forms :binder '("match-lambda" "match-lambda*")
  :shape :match-lambda)
(define-forms :binder '("mlet" "mlet*") :shape :mlet)
(define-forms :binder '("use-modules" "import") :shape :modules)


;;; Special forms and macros

(define-forms :special '("if" "begin" "set!" "and" "or" "when" "unless"
                         "cond" "case" "cond-expand" "delay" "delay-force"
                         "make-parameter" "parameterize" "fluid-let"
                         "define-values" "eval-when" "and-let*" "assert"
                         "include" "export" "re-export" "mbegin"
                         "with-monad" "with-imported-modules"
                         "with-extensions" "modify-phases" "gexp"
                         "ungexp" "syntax-case" "with-syntax"
                         "let-syntax" "letrec-syntax" "the-environment"))

(define-forms :data '("quote" "quasiquote" "syntax" "quasisyntax"))
