(defpackage :clide/elisp/elisp
  (:use :cl)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-detail)
  (:import-from :clide/sexp/dialect
                #:dialect
                #:register-dialect
                #:scan-text)
  (:import-from :clide/sexp/tokens
                #:spelling-type
                #:lambda-list-keyword-p
                #:skipped-type
                #:walk-binder
                #:emit
                #:emit-symbol
                #:code-children
                #:variable-node-p
                #:list-node-p
                #:bare-name
                #:bound
                #:walk-all
                #:walk-code
                #:walk-datum
                #:walk-body
                #:walk-skipped-children)
  (:import-from :clide/sexp/paredit
                #:skipped-kind
                #:delimiters)
  (:import-from :clide/sexp/document
                #:definers)
  (:import-from :clide/elisp/reader
                #:scan)
  (:import-from :clide/elisp/lexicon
                #:lambda-word-p
                #:constant-word-p)
  (:import-from :clide/elisp/forms
                #:*forms*)
  (:export #:elisp-dialect)
  (:documentation "Emacs Lisp as a dialect of sexp.

The scanner is reader.lisp and the table of forms forms.lisp.  Here is
what only Emacs Lisp has: condition-case, whose variable is bound in
its handlers, and the patterns of pcase.  The dialect registers itself
when this file loads."))

(in-package :clide/elisp/elisp)


;;; Code:

(defclass elisp-dialect (dialect) ()
  (:documentation "Emacs Lisp."))

(defmethod scan-text ((dialect elisp-dialect) text &key features)
  "Scan TEXT as Emacs Lisp."
  (scan text :features features))

(defmethod delimiters ((dialect elisp-dialect))
  "The characters that end a token in Emacs Lisp."
  "()[]\"';`,")

(defmethod skipped-kind ((dialect elisp-dialect) node)
  "Say what the scanner skipped as NODE: a comment, or junk."
  (if (eq (node-detail node) :line-comment)
      :comment
      :junk))

(defmethod skipped-type ((dialect elisp-dialect) first second)
  "A #! line at the start is a comment."
  (if (and (char= first #\#) (eql second #\!))
      "comment"
      (call-next-method)))


;;; Spelling

(defmethod spelling-type ((dialect elisp-dialect) lower)
  "t and nil are constants; the words of a lambda list are keywords."
  (cond ((constant-word-p lower) "constantLanguage")
        ((lambda-word-p lower) "lambdaKeyword")))

(defmethod lambda-list-keyword-p ((dialect elisp-dialect) lower)
  "True when LOWER is a word of a lambda list, as &optional."
  (lambda-word-p lower))


;;; Documents

(defparameter *definers*
  '(("defun" . "function")
    ("cl-defun" . "function")
    ("defsubst" . "function")
    ("cl-defsubst" . "function")
    ("define-inline" . "function")
    ("cl-defmethod" . "function")
    ("ert-deftest" . "function")
    ("defmacro" . "macro")
    ("cl-defmacro" . "macro")
    ("cl-defgeneric" . "generic")
    ("defvar" . "variable")
    ("defvar-local" . "variable")
    ("defcustom" . "variable")
    ("defconst" . "constant")
    ("defface" . "variable")
    ("define-minor-mode" . "function")
    ("define-derived-mode" . "function")
    ("cl-defstruct" . "class")
    ("defclass" . "class"))
  "The head of a definition form, and what it defines.")

(defmethod definers ((dialect elisp-dialect))
  "The definition forms of Emacs Lisp."
  *definers*)


;;; Binding forms

(defun walk-handler (handler names)
  "Walk HANDLER of condition-case, (conditions body...), with the
variables NAMES in scope in its body."
  (cond ((list-node-p handler)
         (walk-skipped-children handler)
         (let ((items (code-children handler)))
           (when items
             (walk-datum (first items)))
           (walk-body (rest items) names)))
        (t (walk-code handler))))

(defmethod walk-binder ((dialect elisp-dialect)
                        (shape (eql :condition-case)) parts)
  "Walk (condition-case var body handler...): the variable is bound in
the handlers, and nil for var binds nothing."
  (let ((var (first parts)))
    (cond ((and var (variable-node-p var)
                (string/= (bare-name var) "nil"))
           (let ((names (list (bound var "localVariable"))))
             (when (second parts)
               (walk-code (second parts)))
             (dolist (handler (cddr parts))
               (walk-handler handler names))))
          (t
           (when var
             (walk-code var))
           (when (second parts)
             (walk-code (second parts)))
           (dolist (handler (cddr parts))
             (walk-handler handler '()))))))


;;; Patterns of pcase

(defparameter *pattern-heads*
  '("or" "and" "pred" "guard" "app" "let" "seq" "map" "cl-type" "rx"
    "quote" "eieio")
  "The heads that mean something in a pcase pattern.")

(defun pattern-variables (node)
  "Walk the pcase pattern NODE, and return the variables it binds, as an
alist for *LOCALS*."
  (cond ((null node) '())
        ((variable-node-p node)
         (cond ((member (bare-name node) '("_" "t" "nil") :test #'string=)
                (walk-datum node)
                '())
               (t (list (bound node "localVariable")))))
        ((eq :quote (node-kind node)) (quote-variables node))
        ((list-node-p node) (list-pattern-variables node))
        (t (walk-datum node)
           '())))

(defun quote-variables (node)
  "Walk the quoted pattern NODE: 'x is data and `x binds what ,x names."
  (let ((child (first (code-children node))))
    (walk-skipped-children node)
    (cond ((null child) '())
          ((equal "`" (node-detail node))
           (emit (node-start node) (node-start child) "quote")
           (backquote-variables child))
          (t
           (emit (node-start node) (node-start child) "quote")
           (walk-datum child)
           '()))))

(defun backquote-variables (node)
  "Walk NODE of a backquoted pattern, and return the variables the
commas in it name."
  (cond ((member (node-kind node) '(:list :vector))
         (walk-skipped-children node)
         (loop :for item :in (code-children node)
               :append (backquote-variables item)))
        ((and (eq :quote (node-kind node)) (equal "," (node-detail node)))
         (let ((child (first (code-children node))))
           (when child
             (emit (node-start node) (node-start child) "quote"))
           (pattern-variables child)))
        (t (walk-datum node)
           '())))

(defun list-pattern-variables (node)
  "Walk the list pattern NODE, as (or ...) or (pred f), and return the
variables it binds."
  (walk-skipped-children node)
  (let* ((items (code-children node))
         (head (first items))
         (name (and head (variable-node-p head) (bare-name head))))
    (cond ((and name (member name '("pred" "guard") :test #'string=))
           (emit-symbol head "special")
           (walk-all (rest items))
           '())
          ((and name (string= name "app"))
           (emit-symbol head "special")
           (when (second items)
             (walk-code (second items)))
           (loop :for item :in (cddr items)
                 :append (pattern-variables item)))
          ((and name (string= name "let"))
           (emit-symbol head "special")
           (prog1 (pattern-variables (second items))
             (when (third items)
               (walk-code (third items)))))
          ((and name (member name *pattern-heads* :test #'string=))
           (emit-symbol head "special")
           (loop :for item :in (rest items)
                 :append (pattern-variables item)))
          (t
           (loop :for item :in items
                 :append (pattern-variables item))))))

(defun walk-pcase-clause (clause)
  "Walk CLAUSE of pcase, (pattern body...): the pattern's variables are
in scope in the body."
  (cond ((list-node-p clause)
         (walk-skipped-children clause)
         (let ((items (code-children clause)))
           (walk-body (rest items) (pattern-variables (first items)))))
        (t (walk-code clause))))

(defmethod walk-binder ((dialect elisp-dialect) (shape (eql :pcase))
                        parts)
  "Walk (pcase expr (pattern body...)...)."
  (when parts
    (walk-code (first parts)))
  (mapc #'walk-pcase-clause (rest parts)))

(defmethod walk-binder ((dialect elisp-dialect) (shape (eql :pcase-let))
                        parts)
  "Walk (pcase-let ((pattern expr)...) body)."
  (cond ((list-node-p (first parts))
         (walk-skipped-children (first parts))
         (let ((names '()))
           (dolist (spec (remove-if-not #'list-node-p
                                        (code-children (first parts))))
             (walk-skipped-children spec)
             (let ((items (code-children spec)))
               (setf names (append (pattern-variables (first items))
                                   names))
               (walk-all (rest items))))
           (walk-body (rest parts) names)))
        (t (walk-all parts))))


;;; Registration

(register-dialect (make-instance 'elisp-dialect
                                 :name "Emacs Lisp"
                                 :language-ids '("emacs-lisp" "elisp")
                                 :forms *forms*))
