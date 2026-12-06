(defpackage :clide/reader/common-lisp
  (:use :cl)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-children
                #:node-detail)
  (:import-from :clide/sexp/dialect
                #:*dialect*
                #:dialect
                #:register-dialect
                #:scan-text)
  (:import-from :clide/sexp/tokens
                #:spelling-type
                #:lambda-list-keyword-p
                #:symbol-prefix-end
                #:strip-prefix
                #:special-symbol
                #:skipped-type
                #:head-form
                #:walk-dispatch
                #:walk-binder
                #:walk-shape
                #:walk-name-option
                #:walk-specializer
                #:*text*
                #:*quoted*
                #:*locals*
                #:emit
                #:emit-node
                #:emit-symbol
                #:code-children
                #:symbol-node-p
                #:variable-node-p
                #:list-node-p
                #:bare-name
                #:text-of
                #:bound
                #:walk
                #:walk-all
                #:walk-code
                #:walk-datum
                #:walk-datum-all
                #:walk-symbol
                #:walk-body
                #:walk-skipped-children
                #:lambda-list-names
                #:plain-names)
  (:import-from :clide/sexp/paredit
                #:skipped-kind)
  (:import-from :clide/sexp/document
                #:definers
                #:plain-name
                #:feature-test-node-p)
  (:import-from :clide/reader/reader
                #:scan)
  (:import-from :clide/reader/lexicon
                #:lambda-keyword-p
                #:loop-keyword-p
                #:standard-type-p
                #:strip-package)
  (:import-from :clide/reader/forms
                #:*forms*
                #:form-code-keys
                #:form-lambda-keys
                #:form-slot-keys)
  (:export #:common-lisp-dialect)
  (:documentation "Common Lisp as a dialect of sexp.

The scanner is Eclector, in reader.lisp; the table of forms is in
forms.lisp.  Here is what only Common Lisp has: package prefixes, #:
and #+ and #-, loop, handler clauses, classes and structures.  The
dialect registers itself, as the default one, when this file loads."))

(in-package :clide/reader/common-lisp)


;;; Code:

(defclass common-lisp-dialect (dialect) ()
  (:documentation "Common Lisp, scanned with Eclector."))

(defmethod scan-text ((dialect common-lisp-dialect) text
                      &key (features *features*))
  "Scan TEXT with Eclector; FEATURES decide #+ and #-."
  (scan text :features features))


;;; Spelling

(defun uninterned-p (text)
  "True when TEXT is written #:name."
  (and (>= (length text) 2) (string= "#:" text :end2 2)))

(defun package-prefix-end (name)
  "Return where the package prefix of NAME ends, the position of the
last colon, or NIL when it has none."
  (let ((colon (position #\: name :from-end t)))
    (and colon (plusp colon)
         (not (member (char name 0) '(#\# #\|)))
         colon)))

(defmethod spelling-type ((dialect common-lisp-dialect) lower)
  "Constants, special variables and lambda list keywords, by spelling."
  (let ((n (length lower)))
    (cond ((or (string= lower "t") (string= lower "nil"))
           "constantLanguage")
          ((and (> n 2) (char= (char lower 0) #\+)
                (char= (char lower (1- n)) #\+))
           "constantOther")
          ((and (> n 2) (char= (char lower 0) #\*)
                (char= (char lower (1- n)) #\*))
           "specialVariable")
          ((lambda-keyword-p lower) "lambdaKeyword"))))

(defmethod lambda-list-keyword-p ((dialect common-lisp-dialect) lower)
  "True when LOWER is a lambda list keyword such as &key."
  (lambda-keyword-p lower))

(defmethod symbol-prefix-end ((dialect common-lisp-dialect) name)
  "Return where the package prefix of NAME ends, or NIL."
  (package-prefix-end name))

(defmethod strip-prefix ((dialect common-lisp-dialect) name)
  "Return NAME without its package prefix."
  (strip-package name))

(defmethod special-symbol ((dialect common-lisp-dialect) node text)
  "Record #:name as uninterned and |name| as a bar symbol."
  (cond ((uninterned-p text)
         (emit-node node "uninterned")
         t)
        ((char= (char text 0) #\|)
         (emit-node node "barSymbol")
         t)))

(defmethod skipped-type ((dialect common-lisp-dialect) first second)
  "A branch that #+ or #- removes is suppressed."
  (if (and (char= first #\#) (member second '(#\+ #\-)))
      "suppressed"
      (call-next-method)))

(defmethod head-form ((dialect common-lisp-dialect) text)
  "A head written #:name is no form."
  (and (not (uninterned-p text))
       (call-next-method)))


;;; Reader macros

(defun walk-feature (node)
  "Walk NODE, the feature expression after #+ or #-."
  (case (node-kind node)
    (:list
     (walk-skipped-children node)
     (dolist (child (code-children node))
       (walk-feature child)))
    ((:symbol :keyword)
     (emit-node node
                (if (member (bare-name node) '("and" "or" "not")
                            :test #'string=)
                    "featureOperator"
                    "featureName")))))

(defmethod walk-dispatch ((dialect common-lisp-dialect) node)
  "Walk NODE, a form that begins with #: #+, #-, or another reader macro."
  (let* ((start (node-start node))
         (second (and (< (1+ start) (length *text*))
                      (char *text* (1+ start))))
         (children (code-children node)))
    (cond ((member second '(#\+ #\-))
           (walk-skipped-children node)
           (emit start (+ start 2) "featureTest")
           (when children
             (walk-feature (first children))
             (walk-all (rest children))))
          (t (call-next-method)))))


;;; Types

(defun walk-type-name (node)
  "Record the symbol NODE, which refers to a type.  A constant by its
spelling, as t, is that; a type the standard defines is a type
reference.  Any other is a type candidate, which the reader cannot know
and the running Lisp may say is a type."
  (let ((name (bare-name node)))
    (emit-symbol node (cond ((spelling-type *dialect* name))
                            ((standard-type-p name) "typeReference")
                            (t "typeCandidate")))))

(defun walk-type-names (node)
  "Walk NODE, a type name or a list of them."
  (cond ((list-node-p node)
         (walk-skipped-children node)
         (dolist (item (code-children node))
           (walk-type-names item)))
        ((variable-node-p node) (walk-type-name node))
        (t (walk-datum node))))


(defmethod walk-specializer ((dialect common-lisp-dialect) node)
  "Walk NODE, the specializer of a parameter: a type name, or a list of
an operator and the forms it takes, as (eql form)."
  (cond ((and (list-node-p node) (code-children node))
         (walk-skipped-children node)
         (let ((items (code-children node)))
           (if (symbol-node-p (first items))
               (walk-type-name (first items))
               (walk-datum (first items)))
           (dolist (item (rest items))
             (walk-code item))))
        ((variable-node-p node) (walk-type-name node))
        (t (walk-datum node))))


;;; Binding forms

(defun walk-clauses (parts)
  "Shape :clauses: form (name (var...) body...)..., as handler-case."
  (walk-all (remove nil (list (first parts))))
  (dolist (clause (rest parts))
    (cond ((list-node-p clause)
           (walk-skipped-children clause)
           (let* ((items (code-children clause))
                  (head (first items))
                  (vars (second items)))
             (when (and head (eq :keyword (node-kind head)))
               (walk-symbol head))
             (if (list-node-p vars)
                 (walk-body (cddr items) (lambda-list-names vars))
                 (walk-all (rest items)))))
          (t (walk clause)))))

(defun walk-handlers (parts)
  "Shape :handlers: ((type form)...) body, as handler-bind."
  (cond ((list-node-p (first parts))
         (walk-skipped-children (first parts))
         (dolist (clause (code-children (first parts)))
           (if (list-node-p clause)
               (walk-all (rest (code-children clause)))
               (walk clause)))
         (walk-all (rest parts)))
        (t (walk-all parts))))

(defun loop-variables (node)
  "Record the loop variable NODE, a symbol or a list of them, as bound,
and return the names bound."
  (cond ((variable-node-p node)
         (list (bound node "localVariable")))
        ((list-node-p node) (plain-names node))))

(defun walk-loop (parts)
  "Shape :loop: the clauses of loop.  Its words are special, the
variables after for, as, with and into, and the one in using, are bound,
and everything else is code with those variables in scope."
  (let ((names '())
        (binding '())
        (after nil))
    ;; The variables are bound for the whole loop, so they come first.
    (dolist (part parts)
      (cond ((and (member after '("for" "as" "with" "into") :test #'equal)
                  (or (variable-node-p part) (list-node-p part)))
             (setf names (append (loop-variables part) names))
             (push part binding)
             (setf after nil))
            ((and (equal after "using") (list-node-p part))
             (let ((var (second (code-children part))))
               (when (and var (variable-node-p var))
                 (push (bound var "localVariable") names)))
             (push part binding)
             (setf after nil))
            ((and (variable-node-p part) (loop-keyword-p (text-of part)))
             (setf after (bare-name part)))
            (t (setf after nil))))
    (let ((*locals* (append names *locals*)))
      (dolist (part parts)
        (cond ((member part binding))
              ((and (variable-node-p part) (loop-keyword-p (text-of part)))
               (emit-node part "special"))
              (t (walk part)))))))

(defmethod walk-binder ((dialect common-lisp-dialect)
                        (shape (eql :clauses)) parts)
  "Walk PARTS as the shape :clauses."
  (walk-clauses parts))

(defmethod walk-binder ((dialect common-lisp-dialect)
                        (shape (eql :handlers)) parts)
  "Walk PARTS as the shape :handlers."
  (walk-handlers parts))

(defmethod walk-binder ((dialect common-lisp-dialect)
                        (shape (eql :loop)) parts)
  "Walk PARTS as the shape :loop."
  (walk-loop parts))


;;; Definitions

(defun code-key-p (node keys)
  "True when NODE is a keyword whose lower case spelling is in KEYS."
  (and (eq :keyword (node-kind node))
       (member (bare-name node) keys :test #'string=)
       t))

(defun walk-class-slot (node keys)
  "Walk NODE, a slot of a class: a name, or a list of the name and
options.  The form after a keyword of KEYS is code, the rest data."
  (cond ((list-node-p node)
         (walk-skipped-children node)
         (let ((code nil))
           (dolist (item (code-children node))
             (cond (code (walk-code item)
                         (setf code nil))
                   (t (walk-datum item)
                      (setf code (code-key-p item keys)))))))
        (t (walk-datum node))))

(defun walk-class-option (node keys)
  "Walk NODE, an option of a class: a list of a keyword and its
arguments, which are code when the keyword is one of KEYS."
  (cond ((list-node-p node)
         (walk-skipped-children node)
         (let ((items (code-children node)))
           (when items
             (walk-datum (first items))
             (if (code-key-p (first items) keys)
                 (dolist (item (rest items))
                   (walk-code item))
                 (walk-datum-all (rest items))))))
        (t (walk-datum node))))

(defun walk-class (parts keys)
  "Walk PARTS, the nodes after the name of a class: its superclasses,
its slots and its options, the code being what KEYS say."
  (when parts
    (walk-type-names (first parts)))
  (let ((slots (second parts)))
    (cond ((list-node-p slots)
           (walk-skipped-children slots)
           (dolist (slot (code-children slots))
             (walk-class-slot slot keys)))
          (slots (walk-datum slots))))
  (dolist (option (cddr parts))
    (walk-class-option option keys)))

(defun walk-struct-slot (node)
  "Walk NODE, a slot of a structure: a name, or a list of the name, its
default, which is code, and its options, which are data."
  (cond ((list-node-p node)
         (walk-skipped-children node)
         (let ((items (code-children node)))
           (when items
             (walk-datum (first items)))
           (when (rest items)
             (walk-code (second items)))
           (walk-datum-all (cddr items))))
        (t (walk-datum node))))

(defun walk-struct-option (node lambda-keys slot-keys)
  "Walk NODE, an option of a structure, as (:key argument...), data but
for the lambda list that follows the name in an option of LAMBDA-KEYS
and the slots that follow it in an option of SLOT-KEYS."
  (cond ((list-node-p node)
         (walk-skipped-children node)
         (let ((items (code-children node)))
           (cond ((and items (code-key-p (first items) lambda-keys)
                       (list-node-p (third items)))
                  (walk-datum-all (subseq items 0 2))
                  (lambda-list-names (third items))
                  (walk-datum-all (cdddr items)))
                 ((and items (code-key-p (first items) slot-keys))
                  (walk-datum (first items))
                  (when (second items)
                    (walk-type-names (second items)))
                  (mapc #'walk-struct-slot (cddr items)))
                 (t (walk-datum-all items)))))
        (t (walk-datum node))))

(defmethod walk-shape ((dialect common-lisp-dialect)
                       (shape (eql :class)) parts form)
  "Walk PARTS as the superclasses, slots and options of a class."
  (walk-class parts (form-code-keys form)))

(defmethod walk-shape ((dialect common-lisp-dialect)
                       (shape (eql :struct)) parts form)
  "Walk PARTS as the slots of a structure."
  (declare (ignore form))
  (mapc #'walk-struct-slot parts))

(defmethod walk-name-option ((dialect common-lisp-dialect)
                             (shape (eql :struct)) option form)
  "Walk OPTION as an option of a structure, the name being a list."
  (walk-struct-option option (form-lambda-keys form)
                      (form-slot-keys form)))


;;; The editing and the symbols of a document

(defmethod skipped-kind ((dialect common-lisp-dialect) node)
  "Say what the reader skipped as NODE: a comment, a #+ or #- form, a
form such a test guards, or junk."
  (let ((detail (node-detail node)))
    (cond ((eq detail '*read-suppress*) :reread)
          ((and (consp detail)
                (member (car detail) '(:sharpsign-plus :sharpsign-minus)))
           :feature)
          ((or (eq detail :block-comment)
               (and (consp detail) (eq (car detail) :line-comment)))
           :comment)
          (t :junk))))

(defparameter *definers*
  '(("defun" . "function")
    ("defmacro" . "macro")
    ("defgeneric" . "generic")
    ("defmethod" . "function")
    ("defvar" . "variable")
    ("defparameter" . "variable")
    ("defconstant" . "constant")
    ("defclass" . "class")
    ("defstruct" . "class")
    ("define-condition" . "class")
    ("deftype" . "type"))
  "The head of a definition form, lower case, and what it defines.")

(defmethod definers ((dialect common-lisp-dialect))
  "The definition forms of the standard."
  *definers*)

(defmethod plain-name ((dialect common-lisp-dialect) name)
  "Return NAME without a leading #:."
  (if (uninterned-p name)
      (subseq name 2)
      name))

(defmethod feature-test-node-p ((dialect common-lisp-dialect) text node)
  "True when the dispatch NODE of TEXT is a #+ or #- form."
  (let ((at (1+ (node-start node))))
    (and (< at (length text))
         (find (char text at) "+-")
         t)))


;;; Registration

(register-dialect (make-instance 'common-lisp-dialect
                                 :name "Common Lisp"
                                 :language-ids '("commonlisp")
                                 :forms *forms*)
                  :default t)
