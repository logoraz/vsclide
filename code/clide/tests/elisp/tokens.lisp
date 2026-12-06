(defpackage :clide/tests/elisp/tokens
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:elisp-suite)
  (:import-from :clide/tests/harness/unit
                #:typed)
  (:import-from :clide/sexp/dialect
                #:find-dialect)
  (:documentation "The color tokens of Emacs Lisp."))

(in-package :clide/tests/elisp/tokens)


;;; Code:

(in-suite elisp-suite)

(defun elisp (text)
  "Return the tokens of TEXT, read as Emacs Lisp, as (type . text) pairs."
  (typed text :dialect (find-dialect "emacs-lisp")))

(test elisp-tokens-atoms
  "Constants, characters, quotes and comments."
  (is (equal '(("constantLanguage" . "t") ("constantLanguage" . "nil")
               ("keywordSymbol" . ":k") ("character" . "?\\C-a")
               ("number" . "#xFF") ("string" . "\"s\""))
             (elisp "t nil :k ?\\C-a #xFF \"s\"")))
  (is (equal '(("quote" . "'") ("quote" . "`") ("quote" . ",")
               ("quote" . ",@") ("functionQuote" . "#'")
               ("functionCall" . "foo"))
             (elisp "'a `b ,c ,@d #'foo")))
  (is (equal '(("comment" . "#!/usr/bin/emacs") ("comment" . "; c"))
             (elisp "#!/usr/bin/emacs
; c"))))

(test elisp-tokens-defun
  "A definition names its function and binds its parameters."
  (is (equal '(("definer" . "defun") ("functionName" . "f")
               ("parameter" . "a") ("lambdaKeyword" . "&optional")
               ("parameter" . "b") ("lambdaKeyword" . "&rest")
               ("parameter" . "r") ("string" . "\"doc\"")
               ("special" . "interactive") ("string" . "\"p\"")
               ("parameter" . "a"))
             (elisp "(defun f (a &optional b &rest r) \"doc\"
  (interactive \"p\") a)")))
  (is (equal '(("definerVariable" . "defvar") ("variableName" . "v")
               ("number" . "1"))
             (elisp "(defvar v 1)")))
  (is (equal '(("definerType" . "cl-defstruct") ("typeName" . "point"))
             (elisp "(cl-defstruct point)"))))

(test elisp-tokens-binders
  "let, dolist and cl-labels bind for their bodies."
  (is (equal '(("special" . "let") ("localVariable" . "x")
               ("number" . "1") ("localVariable" . "y")
               ("localVariable" . "x") ("localVariable" . "y"))
             (elisp "(let ((x 1) y) x y)")))
  (is (equal '(("special" . "dolist") ("localVariable" . "i")
               ("quote" . "'") ("number" . "1")
               ("localVariable" . "i"))
             (elisp "(dolist (i '(1)) i)")))
  (is (equal '(("special" . "cl-labels") ("localFunction" . "f")
               ("parameter" . "n") ("localFunction" . "f")
               ("parameter" . "n") ("localFunction" . "f"))
             (elisp "(cl-labels ((f (n) (f n))) (f))"))))

(test elisp-tokens-condition-case
  "The variable of condition-case is bound in the handlers only."
  (is (equal '(("special" . "condition-case") ("localVariable" . "err")
               ("functionCall" . "foo") ("functionCall" . "message")
               ("localVariable" . "err"))
             (elisp "(condition-case err (foo) (error (message err)))")))
  (is (equal '(("special" . "condition-case")
               ("constantLanguage" . "nil") ("functionCall" . "foo")
               ("functionCall" . "bar"))
             (elisp "(condition-case nil (foo) (error (bar)))"))))

(test elisp-tokens-pcase
  "A pcase pattern binds its bare symbols and the commas of a backquote."
  (is (equal '(("special" . "pcase") ("quote" . "`") ("quote" . ",")
               ("localVariable" . "a") ("quote" . ",")
               ("localVariable" . "b") ("localVariable" . "a")
               ("localVariable" . "b"))
             (elisp "(pcase x (`(,a . ,b) a b))")))
  (is (equal '(("special" . "pcase") ("number" . "1")
               ("special" . "pred") ("number" . "2"))
             (elisp "(pcase 1 ((pred numberp) 2))"))))
