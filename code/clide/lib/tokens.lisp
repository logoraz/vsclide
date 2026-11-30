(defpackage :clide/lib/tokens
  (:use :cl)
  (:import-from :clide/lib/reader
                #:scan
                #:node-kind
                #:node-start
                #:node-end
                #:node-children)
  (:import-from :clide/lib/lexicon
                #:lambda-keyword-p
                #:loop-keyword-p
                #:standard-type-p
                #:strip-package)
  (:import-from :clide/lib/forms
                #:find-form
                #:form-role
                #:form-kind
                #:form-shape
                #:form-code-keys
                #:form-lambda-keys
                #:form-slot-keys)
  (:export #:tokenize
           #:token-start
           #:token-end
           #:token-type)
  (:documentation "Color tokens for Lisp source text, from the reader.

TOKENIZE says what each part of a text is: a comment, a string, a
definition and the name it defines, a parameter and where it is used,
the head of a call.  The types are the names of the semantic tokens
jekyl legends; the text is not evaluated and no image is asked."))

(in-package :clide/lib/tokens)


;;; Code:

(defstruct (token (:constructor make-token (start end type)))
  "A stretch of text, START to END as character offsets, of TYPE, a
string."
  start end type)

(defvar *text* ""
  "The text being tokenized.")

(defvar *tokens* '()
  "The tokens found so far, newest first.")

(defvar *quoted* nil
  "True while walking data, where a list is no call.")

(defvar *locals* '()
  "The names in scope that the code binds, an alist of lower case name
and token type.")

(defvar *local-functions* '()
  "The names of the local functions in scope, lower case.")

(defvar *types* '()
  "The names of the types the text has defined so far, lower case.")

(defun emit (start end type)
  "Record the stretch START to END as TYPE, when it is not empty."
  (when (< start end)
    (push (make-token start end type) *tokens*)))

(defun emit-node (node type)
  "Record the whole of NODE as TYPE."
  (emit (node-start node) (node-end node) type))

(defun text-of (node)
  "Return the text NODE covers."
  (subseq *text* (node-start node) (node-end node)))

(defun code-children (node)
  "Return the children of NODE that are not skipped input."
  (remove :skipped (node-children node) :key #'node-kind))

(defun symbol-node-p (node)
  "True when NODE is a symbol or a keyword."
  (member (node-kind node) '(:symbol :keyword)))

(defun bare-name (node)
  "Return the lower case name of the symbol NODE, without a package."
  (string-downcase (strip-package (text-of node))))


;;; Skipped input

(defun trim-end (start end)
  "Return END moved back over the white space that ends the text from
START."
  (loop :while (and (> end start)
                    (member (char *text* (1- end))
                            '(#\Space #\Tab #\Newline #\Return)))
        :do (decf end))
  end)

(defun walk-skipped (node)
  "Record NODE, input the reader skipped: a comment, or a branch that
#+ or #- removes.  Anything else, as a stray parenthesis, is left."
  (let* ((start (node-start node))
         (end (trim-end start (node-end node)))
         (first (char *text* start))
         (second (and (< (1+ start) (length *text*))
                      (char *text* (1+ start)))))
    (cond ((char= first #\;) (emit start end "comment"))
          ((and (char= first #\#) (eql second #\|))
           (emit start end "blockComment"))
          ((and (char= first #\#) (member second '(#\+ #\-)))
           (emit start end "suppressed")))))

(defun walk-skipped-children (node)
  "Record the comments among the children of NODE."
  (dolist (child (node-children node))
    (when (eq :skipped (node-kind child))
      (walk-skipped child))))


;;; Atoms

(defun static-type (lower)
  "Return the token type the name LOWER, lower case and without a
package, has by its spelling alone, or NIL."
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

(defun emit-symbol (node type)
  "Record the symbol NODE as TYPE, its package prefix, if any, as a
namespace."
  (let* ((text (text-of node))
         (colon (package-prefix-end text))
         (start (node-start node)))
    (cond (colon
           (emit start (+ start colon) "namespace")
           (emit (+ start colon 1) (node-end node) type))
          (t (emit-node node type)))))

(defun walk-symbol (node)
  "Record the symbol or keyword NODE as what its spelling and scope
say it is."
  (let ((text (text-of node)))
    (cond ((eq :keyword (node-kind node))
           (emit-node node "keywordSymbol"))
          ((string= text ".") nil)
          ((uninterned-p text)
           (emit-node node "uninterned"))
          ((char= (char text 0) #\|)
           (emit-node node "barSymbol"))
          (t
           (let* ((lower (bare-name node))
                  (local (and (not *quoted*)
                              (cdr (assoc lower *locals*
                                          :test #'string=))))
                  (type (or (static-type lower) local)))
             (when type
               (emit-symbol node type)))))))

(defun walk-string (node)
  "Record the string NODE, its escapes apart from the rest."
  (let ((from (node-start node))
        (end (node-end node))
        (at (1+ (node-start node))))
    (loop :while (< at end)
          :do (cond ((and (char= (char *text* at) #\\) (< (1+ at) end))
                     (emit from at "string")
                     (emit at (+ at 2) "escape")
                     (setf from (+ at 2)
                           at (+ at 2)))
                    (t (incf at))))
    (emit from end "string")))


;;; Walking forms

(declaim (ftype function walk walk-code walk-datum))

(defun walk-all (nodes)
  "Walk NODES, each as the current mode says."
  (dolist (node nodes)
    (walk node)))

(defun walk-code (node)
  "Walk NODE as code, where a list is a call."
  (let ((*quoted* nil))
    (walk node)))

(defun walk-datum (node)
  "Walk NODE as data, where a list is no call."
  (let ((*quoted* t))
    (walk node)))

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

(defun walk-dispatch (node)
  "Walk NODE, a form that begins with #: #+, #-, or another reader macro."
  (walk-skipped-children node)
  (let* ((start (node-start node))
         (second (and (< (1+ start) (length *text*))
                      (char *text* (1+ start))))
         (children (code-children node)))
    (cond ((member second '(#\+ #\-))
           (emit start (+ start 2) "featureTest")
           (when children
             (walk-feature (first children))
             (walk-all (rest children))))
          (t
           (let ((prefix-end (if children
                                 (node-start (first children))
                                 (node-end node))))
             (emit start (trim-end start prefix-end) "readerMacro")
             (let ((*quoted* t))
               (walk-all children)))))))

(defun walk-quote (node)
  "Walk NODE, a quoted form: 'x `x ,x ,@x or #'x."
  (walk-skipped-children node)
  (let* ((start (node-start node))
         (first (char *text* start))
         (child (first (code-children node)))
         (prefix-end (if child (node-start child) (node-end node))))
    (cond ((char= first #\#)
           (emit start prefix-end "functionQuote")
           (when child
             (if (symbol-node-p child)
                 (unless (eq :keyword (node-kind child))
                   (emit-symbol child "functionCall"))
                 (walk-code child))))
          ((char= first #\,)
           (emit start prefix-end "quote")
           (when child (walk-code child)))
          (t
           (emit start prefix-end "quote")
           (when child (walk-datum child))))))

(defun walk (node)
  "Walk NODE, recording what its parts are."
  (case (node-kind node)
    (:skipped (walk-skipped node))
    (:string (walk-string node))
    (:character (emit-node node "character"))
    (:number (emit-node node "number"))
    ((:symbol :keyword) (walk-symbol node))
    (:quote (walk-quote node))
    (:vector (walk-skipped-children node)
     (let ((*quoted* t))
       (walk-all (code-children node))))
    (:dispatch (walk-dispatch node))
    (:list (walk-skipped-children node)
     (if *quoted*
         (walk-all (code-children node))
         (walk-call node (code-children node))))))


;;; Lambda lists and bindings

(defun bind (node type)
  "Record the symbol NODE as a binding of TYPE, and return its name."
  (emit-node node type)
  (bare-name node))

(defun variable-node-p (node)
  "True when NODE is a symbol that can name a variable."
  (and (symbol-node-p node)
       (not (eq :keyword (node-kind node)))
       (string/= "." (text-of node))))

(defun bound (node type)
  "Record the variable NODE as bound, of TYPE, and return its entry for
*LOCALS*."
  (cons (bind node type) type))

(defun walk-type-name (node)
  "Record the symbol NODE, which names a type, as what it is: a constant
by its spelling, as t; a type the standard defines; a type the text
defined above, as its definition is; or nothing, when it is not known."
  (let* ((name (bare-name node))
         (type (cond ((static-type name))
                     ((standard-type-p name) "standardType")
                     ((member name *types* :test #'string=)
                      "typeName"))))
    (if type
        (emit-symbol node type)
        (walk-datum node))))

(defun walk-type-names (node)
  "Walk NODE, a type name or a list of them."
  (cond ((list-node-p node)
         (walk-skipped-children node)
         (dolist (item (code-children node))
           (walk-type-names item)))
        ((variable-node-p node) (walk-type-name node))
        (t (walk-datum node))))

(defun walk-specializer (node)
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

(defun lambda-list-names (node &optional specialized)
  "Record the lambda list NODE: its parameters, its keywords and the
code of its defaults.  Return the names bound, as an alist of name and
token type for *LOCALS*.  When SPECIALIZED, a required parameter may be
a list of the name and a specializer."
  (let ((names '()))
    (labels ((visit (list)
               (walk-skipped-children list)
               (dolist (item (code-children list))
                 (cond ((variable-node-p item)
                        (cond ((lambda-keyword-p (bare-name item))
                               (setf specialized nil)
                               (emit-node item "lambdaKeyword"))
                              (t (push (bound item "parameter") names))))
                       ((eq :list (node-kind item))
                        (let ((parts (code-children item)))
                          (cond ((and parts (eq :list (node-kind
                                                       (first parts))))
                                 (visit (first parts))
                                 (walk-all (rest parts)))
                                ((and parts specialized
                                      (variable-node-p (first parts)))
                                 (push (bound (first parts) "parameter")
                                       names)
                                 (when (rest parts)
                                   (walk-specializer (second parts)))
                                 (walk-datum-all (cddr parts)))
                                ((and parts (variable-node-p (first parts)))
                                 (push (bound (first parts) "parameter")
                                       names)
                                 (dolist (part (rest parts))
                                   (if (variable-node-p part)
                                       (push (bound part "parameter") names)
                                       (walk-code part))))
                                (t (walk-all parts)))))
                       (t (walk-code item))))))
      (visit node))
    names))

(defun binding-names (node)
  "Record the binding list NODE of a let: variables, each a symbol or
(var init...), and their forms.  Return the names bound, as for
LAMBDA-LIST-NAMES."
  (let ((names '()))
    (walk-skipped-children node)
    (dolist (item (code-children node))
      (cond ((variable-node-p item)
             (push (bound item "localVariable") names))
            ((eq :list (node-kind item))
             (walk-skipped-children item)
             (let ((parts (code-children item)))
               (when (and parts (variable-node-p (first parts)))
                 (push (bound (first parts) "localVariable") names))
               (walk-all (rest parts))))))
    names))

(defun plain-names (node)
  "Record the symbols of the list NODE as variables, and return the
names bound.  Nested lists are searched too."
  (let ((names '()))
    (walk-skipped-children node)
    (dolist (item (code-children node))
      (cond ((variable-node-p item)
             (push (bound item "localVariable") names))
            ((eq :list (node-kind item))
             (setf names (append (plain-names item) names)))))
    names))

(defun walk-body (nodes names &optional functions)
  "Walk NODES as code with the variables NAMES and the local FUNCTIONS,
a list of names, in scope as well."
  (let ((*locals* (append names *locals*))
        (*local-functions* (append functions *local-functions*)))
    (walk-all nodes)))

(defun list-node-p (node)
  "True when NODE is a list."
  (and node (eq :list (node-kind node))))


;;; Binding forms
;;;
;;; One function for each shape of forms.lisp.  PARTS are the nodes after
;;; the head; each puts the names it binds in scope for the body only.

(defun walk-let (parts)
  "Shape :let: ((var init)...) body."
  (cond ((list-node-p (first parts))
         (walk-body (rest parts) (binding-names (first parts))))
        (t (walk-all parts))))

(defun walk-simple (parts)
  "Shape :simple: (var form...) body."
  (let ((spec (first parts)))
    (cond ((list-node-p spec)
           (walk-skipped-children spec)
           (let* ((items (code-children spec))
                  (var (first items))
                  (names (and var (variable-node-p var)
                              (list (bound var "localVariable")))))
             (walk-all (rest items))
             (walk-body (rest parts) names)))
          (t (walk-all parts)))))

(defun walk-values (parts)
  "Shape :values: (var...) form body."
  (cond ((list-node-p (first parts))
         (let ((names (binding-names (first parts))))
           (walk-all (remove nil (list (second parts))))
           (walk-body (cddr parts) names)))
        (t (walk-all parts))))

(defun walk-destructure (parts)
  "Shape :destructure: lambda-list form body."
  (cond ((list-node-p (first parts))
         (let ((names (lambda-list-names (first parts))))
           (walk-all (remove nil (list (second parts))))
           (walk-body (cddr parts) names)))
        (t (walk-all parts))))

(defun walk-lambda (parts)
  "Shape :lambda: lambda-list body."
  (cond ((list-node-p (first parts))
         (walk-body (rest parts) (lambda-list-names (first parts))))
        (t (walk-all parts))))

(defun walk-functions (parts recursive)
  "Shapes :functions and :recursive: ((name lambda-list body...)...) body.
The names are local functions, in scope in the body and, when
RECURSIVE, in the functions."
  (cond ((list-node-p (first parts))
         (walk-skipped-children (first parts))
         (let* ((specs (remove-if-not #'list-node-p
                                      (code-children (first parts))))
                (names '()))
           (dolist (spec specs)
             (walk-skipped-children spec)
             (let ((name (first (code-children spec))))
               (when (and name (variable-node-p name))
                 (push (bind name "localFunction") names))))
           (dolist (spec specs)
             (let ((items (rest (code-children spec))))
               (when (list-node-p (first items))
                 (walk-body (rest items)
                            (lambda-list-names (first items))
                            (and recursive names)))))
           (walk-body (rest parts) '() names)))
        (t (walk-all parts))))

(defun walk-do (parts)
  "Shape :do: ((var init step)...) (test result...) body.  The end
clause is a list of forms, not a call."
  (cond ((list-node-p (first parts))
         (let ((names (binding-names (first parts)))
               (end (second parts)))
           (walk-body (cddr parts) names)
           (when end
             (cond ((list-node-p end)
                    (walk-skipped-children end)
                    (walk-body (code-children end) names))
                   (t (walk-body (list end) names))))))
        (t (walk-all parts))))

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

(defun walk-names (parts)
  "Shape :names: (name...) body, as with-gensyms."
  (cond ((list-node-p (first parts))
         (walk-body (rest parts) (plain-names (first parts))))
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

(defun walk-binder (shape parts)
  "Walk PARTS, the nodes after the head of a binding form of SHAPE."
  (ecase shape
    (:let (walk-let parts))
    (:simple (walk-simple parts))
    (:values (walk-values parts))
    (:destructure (walk-destructure parts))
    (:lambda (walk-lambda parts))
    (:functions (walk-functions parts nil))
    (:recursive (walk-functions parts t))
    (:do (walk-do parts))
    (:clauses (walk-clauses parts))
    (:handlers (walk-handlers parts))
    (:names (walk-names parts))
    (:loop (walk-loop parts))))


;;; Definitions

(defun walk-datum-all (nodes)
  "Walk NODES as data."
  (dolist (node nodes)
    (walk-datum node)))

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

(defun note-type (node kind)
  "Remember the name NODE, when KIND says it defines a type, so that
the text below can refer to it."
  (when (eq kind :type)
    (pushnew (bare-name node) *types* :test #'string=)))

(defun walk-definition (head parts form)
  "Walk a definition form: HEAD, the node of defun or the like, PARTS,
the nodes after it, and FORM, what the table says of it."
  (let ((kind (form-kind form))
        (shape (form-shape form)))
    (emit-symbol head (ecase kind
                        (:function "definer")
                        (:variable "definerVariable")
                        ((:type :package) "definerType")))
    (let ((name (first parts))
          (name-type (ecase kind
                       (:function "functionName")
                       (:variable "variableName")
                       (:type "typeName")
                       (:package "packageName")))
          (rest (rest parts)))
      (when name
        (cond ((symbol-node-p name)
               (emit-symbol name name-type)
               (note-type name kind))
              ((list-node-p name)
               (walk-skipped-children name)
               (let ((inside (code-children name)))
                 (cond ((eq kind :function)
                        (emit-node name name-type))
                       ((and inside (symbol-node-p (first inside)))
                        (emit-symbol (first inside) name-type)
                        (note-type (first inside) kind)
                        (if (eq shape :struct)
                            (dolist (option (rest inside))
                              (walk-struct-option
                               option (form-lambda-keys form)
                               (form-slot-keys form)))
                            (walk-datum-all (rest inside))))))))
        (ecase shape
          ((:lambda-list :method)
           (let ((list (find :list rest :key #'node-kind)))
             (if list
                 (let ((before (subseq rest 0 (position list rest)))
                       (after (rest (member list rest))))
                   (walk-datum-all before)
                   (walk-body after (lambda-list-names
                                     list (eq shape :method))))
                 (walk-all rest))))
          (:code (walk-all rest))
          (:class (walk-class rest (form-code-keys form)))
          (:struct (mapc #'walk-struct-slot rest))
          (:data (walk-datum-all rest)))))))


;;; Calls

(defun walk-head (head)
  "Record HEAD, the symbol that begins a call: a local function when one
is in scope, else a function call, unless its spelling says otherwise."
  (let* ((lower (bare-name head))
         (type (or (static-type lower)
                   (and (member lower *local-functions* :test #'string=)
                        "localFunction")
                   "functionCall")))
    (emit-symbol head type)))

(defun walk-call (node items)
  "Walk the list NODE, whose code is ITEMS, as a call, a binding or
definition form, or a macro use, as the table of forms says."
  (declare (ignore node))
  (let ((head (first items))
        (parts (rest items)))
    (cond ((null head) nil)
          ((not (eq :symbol (node-kind head)))
           (walk-all items))
          (t
           (let* ((text (text-of head))
                  (form (and (not (uninterned-p text))
                             (not (member (bare-name head) *local-functions*
                                          :test #'string=))
                             (find-form text))))
             (case (and form (form-role form))
               (:definer (walk-definition head parts form))
               (:binder
                (emit-symbol head "special")
                (walk-binder (form-shape form) parts))
               (:data
                (emit-symbol head "special")
                (walk-datum-all parts))
               (:special
                (emit-symbol head "special")
                (walk-all parts))
               (t
                (walk-head head)
                (walk-all parts))))))))


;;; Entry point

(defun utf16-offsets (text)
  "Return a function from a character offset in TEXT to the offset of
the same place counted in UTF-16 code units, which the editor uses.
Characters above #xFFFF take two units."
  (if (notany (lambda (char) (> (char-code char) #xffff)) text)
      #'identity
      (let ((table (make-array (1+ (length text)))))
        (let ((units 0))
          (dotimes (i (length text))
            (setf (aref table i) units)
            (incf units (if (> (char-code (char text i)) #xffff) 2 1)))
          (setf (aref table (length text)) units))
        (lambda (offset) (aref table offset)))))

(defun tokenize (text &key (features *features*))
  "Return the color tokens of TEXT, as a list of TOKENs in order, with
offsets counted in UTF-16 code units.  FEATURES decide #+ and #-."
  (let ((*text* text)
        (*tokens* '())
        (*quoted* nil)
        (*locals* '())
        (*local-functions* '())
        (*types* '())
        (units (utf16-offsets text)))
    (walk-all (scan text :features features))
    (let ((end 0)
          (result '()))
      (dolist (token (stable-sort (reverse *tokens*) #'<
                                   :key #'token-start))
        (when (>= (token-start token) end)
          (setf end (token-end token))
          (push (make-token (funcall units (token-start token))
                            (funcall units (token-end token))
                            (token-type token))
                result)))
      (nreverse result))))
