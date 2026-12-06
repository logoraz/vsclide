(defpackage :clide/scheme/scheme
  (:use :cl)
  (:import-from :clide/sexp/node
                #:make-node
                #:node-kind
                #:node-start
                #:node-end
                #:node-detail)
  (:import-from :clide/sexp/dialect
                #:dialect
                #:register-dialect
                #:scan-text)
  (:import-from :clide/sexp/forms
                #:form-shape)
  (:import-from :clide/sexp/tokens
                #:spelling-type
                #:lambda-list-keyword-p
                #:special-symbol
                #:skipped-type
                #:quote-mode
                #:walk-definition
                #:walk-binder
                #:walk-shape
                #:walk-specializer
                #:emit-node
                #:emit-symbol
                #:code-children
                #:symbol-node-p
                #:variable-node-p
                #:list-node-p
                #:bare-name
                #:text-of
                #:bound
                #:bind
                #:walk-all
                #:walk-code
                #:walk-datum
                #:walk-datum-all
                #:walk-body
                #:walk-skipped-children
                #:lambda-list-names
                #:binding-names
                #:plain-names)
  (:import-from :clide/sexp/paredit
                #:skipped-kind
                #:delimiters)
  (:import-from :clide/sexp/document
                #:definers)
  (:import-from :clide/scheme/reader
                #:scan)
  (:import-from :clide/scheme/lexicon
                #:lambda-word-p
                #:constant-word-p
                #:special-word-p
                #:type-word-p)
  (:import-from :clide/scheme/forms
                #:*forms*)
  (:export #:scheme-dialect)
  (:documentation "Scheme as a dialect of sexp: the reports, Guile and
Guix.

The scanner is reader.lisp and the table of forms forms.lisp.  Here is
what only Scheme has: definitions with the name inside the lambda list,
named let, records, modules, syntax-rules, match and the prefixes of
gexps.  The dialect registers itself when this file loads."))

(in-package :clide/scheme/scheme)


;;; Code:

(defclass scheme-dialect (dialect) ()
  (:documentation "Scheme, with the extensions of Guile and Guix."))

(defmethod scan-text ((dialect scheme-dialect) text &key features)
  "Scan TEXT as Scheme."
  (scan text :features features))

(defmethod delimiters ((dialect scheme-dialect))
  "The characters that end a token in Scheme."
  "()[]\"';`,")

(defmethod skipped-kind ((dialect scheme-dialect) node)
  "Say what the scanner skipped as NODE: a comment, or junk."
  (case (node-detail node)
    ((:line-comment :block-comment :datum-comment) :comment)
    (t :junk)))


;;; Spelling

(defparameter *definers*
  '(("define" . "function")
    ("define*" . "function")
    ("define-public" . "function")
    ("define*-public" . "function")
    ("define-inlinable" . "function")
    ("define-once" . "function")
    ("define-method" . "function")
    ("define-generic" . "generic")
    ("define-syntax" . "macro")
    ("define-syntax-rule" . "macro")
    ("define-macro" . "macro")
    ("define-record-type" . "class")
    ("define-immutable-record-type" . "class")
    ("define-record-type*" . "class")
    ("define-class" . "class")
    ("define-configuration" . "class"))
  "The head of a definition form, and what it defines.")

(defmethod definers ((dialect scheme-dialect))
  "The definition forms of Scheme, Guile and Guix."
  *definers*)

(defmethod spelling-type ((dialect scheme-dialect) lower)
  "Constants, else and =>, types written <name>, lambda words, and the
%names Guix gives its globals."
  (cond ((constant-word-p lower) "constantLanguage")
        ((and (> (length lower) 1) (char= (char lower 0) #\%))
         "specialVariable")
        ((special-word-p lower) "special")
        ((type-word-p lower) "typeReference")
        ((lambda-word-p lower) "lambdaKeyword")))

(defmethod lambda-list-keyword-p ((dialect scheme-dialect) lower)
  "True when LOWER is a word of a lambda list, as #:optional."
  (lambda-word-p lower))

(defmethod special-symbol ((dialect scheme-dialect) node text)
  "Record |name| as a bar symbol."
  (when (char= (char text 0) #\|)
    (emit-node node "barSymbol")
    t))

(defmethod skipped-type ((dialect scheme-dialect) first second)
  "A form #; removes is a comment, and #! up to !# a block comment."
  (cond ((and (char= first #\#) (eql second #\;)) "comment")
        ((and (char= first #\#) (eql second #\!)) "blockComment")
        (t (call-next-method))))

(defmethod quote-mode ((dialect scheme-dialect) node)
  "A comma, and what a gexp holds, is code; any other quote, data."
  (if (member (node-detail node)
              '("," ",@" "#," "#,@" "#~" "#$" "#$@" "#+" "#+@")
              :test #'string=)
      :code
      :data))

(defmethod walk-specializer ((dialect scheme-dialect) node)
  "A type of a method, written <name>."
  (if (variable-node-p node)
      (emit-symbol node "typeReference")
      (walk-datum node)))


;;; Definitions

(defun sublist (items)
  "Return a list node that holds ITEMS, nodes in order, or NIL for none."
  (and items
       (make-node :list (node-start (first items))
                  (node-end (car (last items))) items nil)))

(defun lambda-value-p (node)
  "True when NODE is a list that makes a procedure: (lambda ...)."
  (and node (list-node-p node)
       (let ((head (first (code-children node))))
         (and head (symbol-node-p head)
              (member (bare-name head)
                      '("lambda" "lambda*" "case-lambda" "case-lambda*")
                      :test #'string=)))))

(defun walk-define-header (node specialized)
  "Record the header NODE of a definition, (name param...), where the
name may be a header too, as in a curried definition.  Return the
parameters bound, as an alist for *LOCALS*."
  (walk-skipped-children node)
  (let* ((items (code-children node))
         (name (first items))
         (names '()))
    (cond ((list-node-p name)
           (setf names (walk-define-header name specialized)))
          ((and name (variable-node-p name))
           (emit-symbol name "functionName")))
    (let ((params (sublist (rest items))))
      (when params
        (setf names (append (lambda-list-names params specialized)
                            names))))
    names))

(defun walk-define (head parts specialized)
  "Walk a definition HEAD with PARTS: (define (f a) body) or
(define x value).  When SPECIALIZED, a parameter may have a type."
  (let ((name (first parts)))
    (cond ((list-node-p name)
           (emit-symbol head "definer")
           (walk-body (rest parts) (walk-define-header name specialized)))
          ((and name (variable-node-p name))
           (let ((function (lambda-value-p (second parts))))
             (emit-symbol head (if function "definer" "definerVariable"))
             (emit-symbol name (if function "functionName" "variableName"))
             (walk-all (rest parts))))
          (t
           (emit-symbol head "definer")
           (walk-all parts)))))

(defun walk-define-rule (head parts)
  "Walk (define-syntax-rule (name pattern...) template)."
  (emit-symbol head "definer")
  (let ((pattern (first parts)))
    (cond ((list-node-p pattern)
           (walk-skipped-children pattern)
           (let* ((items (code-children pattern))
                  (name (first items))
                  (rest (sublist (rest items))))
             (when (and name (variable-node-p name))
               (emit-symbol name "functionName"))
             (walk-body (rest parts) (and rest (plain-names rest)))))
          (t (walk-all parts)))))

(defun walk-module-spec (node)
  "Record the module specification NODE: (ice-9 match), or one with
options, ((ice-9 match) #:select (match)), or (only (srfi 1) car)."
  (walk-skipped-children node)
  (let* ((items (code-children node))
         (first (first items)))
    (cond ((and first (list-node-p first))
           (walk-module-spec first)
           (walk-datum-all (rest items)))
          ((and first (symbol-node-p first) (list-node-p (second items))
                (member (bare-name first) '("only" "except" "prefix"
                                            "rename")
                        :test #'string=))
           (emit-symbol first "special")
           (walk-module-spec (second items))
           (walk-datum-all (cddr items)))
          (t
           (dolist (item items)
             (if (variable-node-p item)
                 (emit-symbol item "packageName")
                 (walk-datum item)))))))

(defun walk-define-module (head parts)
  "Walk (define-module (name) #:use-module (other) ...)."
  (emit-symbol head "definerType")
  (when (list-node-p (first parts))
    (walk-module-spec (first parts)))
  (let ((modules nil))
    (dolist (part (rest parts))
      (cond ((and modules (list-node-p part))
             (walk-module-spec part)
             (setf modules nil))
            (t
             (setf modules (and (eq :keyword (node-kind part))
                                (member (text-of part)
                                        '("#:use-module" "#:autoload")
                                        :test #'string=)))
             (walk-datum part))))))

(defmethod walk-definition ((dialect scheme-dialect) head parts form)
  "Walk the definitions that Scheme writes its own way."
  (case (form-shape form)
    (:define (walk-define head parts nil))
    (:define-method (walk-define head parts t))
    (:syntax-rule (walk-define-rule head parts))
    (:module (walk-define-module head parts))
    (t (call-next-method))))

(defmethod walk-shape ((dialect scheme-dialect) (shape (eql :record))
                       parts form)
  "Walk (define-record-type name constructor predicate field...)."
  (declare (ignore form))
  (flet ((name-of (node)
           (cond ((null node))
                 ((variable-node-p node) (emit-symbol node "functionName"))
                 (t (walk-datum node)))))
    (let ((constructor (first parts)))
      (cond ((list-node-p constructor)
             (walk-skipped-children constructor)
             (let ((items (code-children constructor)))
               (name-of (first items))
               (walk-datum-all (rest items))))
            (t (name-of constructor))))
    (name-of (second parts))
    (dolist (field (cddr parts))
      (cond ((list-node-p field)
             (walk-skipped-children field)
             (let ((items (code-children field)))
               (when items
                 (walk-datum (first items)))
               (mapc #'name-of (rest items))))
            (t (walk-datum field))))))


;;; Binding forms

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :lambda))
                        parts)
  "Walk (lambda formals body), where the formals may be one symbol."
  (let ((formals (first parts)))
    (cond ((list-node-p formals)
           (walk-body (rest parts) (lambda-list-names formals)))
          ((and formals (variable-node-p formals))
           (walk-body (rest parts) (list (bound formals "parameter"))))
          (t (walk-all parts)))))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :named-let))
                        parts)
  "Walk (let name ((var init)...) body) or (let ((var init)...) body)."
  (let ((name (first parts)))
    (cond ((and name (variable-node-p name) (list-node-p (second parts)))
           (let ((function (bind name "localFunction")))
             (walk-body (cddr parts) (binding-names (second parts))
                        (list function))))
          ((list-node-p name)
           (walk-body (rest parts) (binding-names name)))
          (t (walk-all parts)))))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :let-values))
                        parts)
  "Walk (let-values (((a b) expr)...) body)."
  (cond ((list-node-p (first parts))
         (walk-skipped-children (first parts))
         (let ((names '()))
           (dolist (spec (remove-if-not #'list-node-p
                                        (code-children (first parts))))
             (walk-skipped-children spec)
             (let* ((items (code-children spec))
                    (formals (first items)))
               (cond ((list-node-p formals)
                      (setf names (append (binding-names formals) names)))
                     ((and formals (variable-node-p formals))
                      (push (bound formals "localVariable") names)))
               (walk-all (rest items))))
           (walk-body (rest parts) names)))
        (t (walk-all parts))))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :case-lambda))
                        parts)
  "Walk (case-lambda (formals body)...)."
  (dolist (clause parts)
    (cond ((list-node-p clause)
           (walk-skipped-children clause)
           (let* ((items (code-children clause))
                  (formals (first items)))
             (cond ((list-node-p formals)
                    (walk-body (rest items) (lambda-list-names formals)))
                   ((and formals (variable-node-p formals))
                    (walk-body (rest items)
                               (list (bound formals "parameter"))))
                   (t (walk-all items)))))
          (t (walk-code clause)))))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :rules))
                        parts)
  "Walk (syntax-rules (literal...) (pattern template)...): the symbols
of a pattern are variables in its template."
  (let ((rest parts))
    (when (and rest (variable-node-p (first rest)))
      (pop rest))
    (when (list-node-p (first rest))
      (walk-datum (pop rest)))
    (dolist (clause rest)
      (cond ((list-node-p clause)
             (walk-skipped-children clause)
             (let* ((items (code-children clause))
                    (pattern (first items)))
               (walk-body (rest items)
                          (and (list-node-p pattern)
                               (plain-names pattern)))))
            (t (walk-code clause))))))

(defun walk-match-clause (clause)
  "Walk CLAUSE of match: (pattern body...), the symbols of the pattern
being variables in the body."
  (cond ((list-node-p clause)
         (walk-skipped-children clause)
         (let* ((items (code-children clause))
                (pattern (first items)))
           (walk-body (rest items)
                      (cond ((list-node-p pattern) (plain-names pattern))
                            ((and pattern (variable-node-p pattern))
                             (list (bound pattern "localVariable")))))))
        (t (walk-code clause))))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :match))
                        parts)
  "Walk (match expr (pattern body...)...)."
  (when parts
    (walk-code (first parts)))
  (mapc #'walk-match-clause (rest parts)))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :match-lambda))
                        parts)
  "Walk (match-lambda (pattern body...)...)."
  (mapc #'walk-match-clause parts))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :mlet))
                        parts)
  "Walk (mlet monad ((var expr)...) body)."
  (cond ((and (first parts) (list-node-p (second parts)))
         (walk-code (first parts))
         (walk-body (cddr parts) (binding-names (second parts))))
        (t (walk-all parts))))

(defmethod walk-binder ((dialect scheme-dialect) (shape (eql :modules))
                        parts)
  "Walk (use-modules (a b) (c d)): each list is a module."
  (dolist (part parts)
    (if (list-node-p part)
        (walk-module-spec part)
        (walk-datum part))))


;;; Registration

(register-dialect (make-instance 'scheme-dialect
                                 :name "Scheme"
                                 :language-ids '("scheme")
                                 :forms *forms*))
