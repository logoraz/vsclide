(defpackage :clide/elisp/forms
  (:use :cl)
  (:import-from :clide/sexp/forms
                #:make-forms-table
                #:add-forms)
  (:export #:*forms*)
  (:documentation "What each form of Emacs Lisp does, for the
highlighting: the language, cl-lib, pcase and the usual macros.

Names and nothing else, as clide/reader/forms is for Common Lisp.  The
roles and shapes are those of sexp/forms.lisp, and the shapes that only
Emacs Lisp has, :condition-case, :pcase and :pcase-let, are walked in
elisp.lisp."))

(in-package :clide/elisp/forms)


;;; Code:

(defvar *forms* (make-forms-table)
  "The forms of Emacs Lisp, by name.")

(defun define-forms (role names &rest keys)
  "Say that each of NAMES is a form of ROLE, with the KEYS of ADD-FORMS."
  (apply #'add-forms *forms* role names keys))


;;; Definitions

(define-forms :definer '("defun" "defmacro" "defsubst" "cl-defun"
                         "cl-defmacro" "cl-defsubst" "cl-defgeneric"
                         "define-inline" "ert-deftest")
  :kind :function :shape :lambda-list)

(define-forms :definer '("cl-defmethod") :kind :function :shape :method)

(define-forms :definer '("define-minor-mode" "define-derived-mode"
                         "define-globalized-minor-mode" "define-generic-mode"
                         "define-compilation-mode")
  :kind :function :shape :code)

(define-forms :definer '("defvar" "defconst" "defcustom" "defvar-local"
                         "defface" "defgroup" "defvar-keymap"
                         "defcustom-keymap")
  :kind :variable :shape :code)

(define-forms :definer '("cl-defstruct" "defclass" "cl-deftype"
                         "define-widget")
  :kind :type :shape :data)


;;; Binding forms

(define-forms :binder '("let" "let*" "letrec" "dlet" "lexical-let"
                        "lexical-let*" "cl-letf" "cl-letf*" "if-let"
                        "if-let*" "when-let" "when-let*" "and-let*"
                        "while-let" "cl-symbol-macrolet")
  :shape :let)
(define-forms :binder '("lambda") :shape :lambda)
(define-forms :binder '("dolist" "dotimes" "cl-dolist" "cl-dotimes"
                        "cl-do-symbols")
  :shape :simple)
(define-forms :binder '("cl-flet" "cl-flet*" "cl-macrolet") :shape :functions)
(define-forms :binder '("cl-labels") :shape :recursive)
(define-forms :binder '("cl-multiple-value-bind") :shape :values)
(define-forms :binder '("seq-let" "cl-destructuring-bind") :shape :destructure)
(define-forms :binder '("condition-case" "condition-case-unless-debug")
  :shape :condition-case)
(define-forms :binder '("pcase" "pcase-exhaustive") :shape :pcase)
(define-forms :binder '("pcase-let" "pcase-let*") :shape :pcase-let)


;;; Special forms and macros

(define-forms :special '("if" "progn" "prog1" "prog2" "when" "unless"
                         "while" "cond" "and" "or" "setq" "setq-local"
                         "setq-default" "setf" "push" "pop" "cl-pushnew"
                         "cl-incf" "cl-decf" "save-excursion"
                         "save-restriction" "save-match-data"
                         "save-current-buffer" "with-current-buffer"
                         "with-temp-buffer" "with-output-to-string"
                         "with-syntax-table" "with-demoted-errors"
                         "with-eval-after-load" "eval-when-compile"
                         "eval-and-compile" "unwind-protect" "catch"
                         "ignore-errors" "ignore-error" "cl-block"
                         "cl-return" "cl-return-from" "cl-loop" "cl-case"
                         "cl-ecase" "cl-typecase" "cl-assert"
                         "cl-check-type" "interactive" "function"
                         "declare-function" "use-package" "thread-first"
                         "thread-last" "pcase-setq" "pcase-dolist"
                         "pcase-lambda" "seq-doseq"))

(define-forms :data '("quote" "declare"))
