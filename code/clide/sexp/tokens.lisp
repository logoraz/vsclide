(defpackage :clide/sexp/tokens
  (:use :cl)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-children)
  (:import-from :clide/sexp/dialect
                #:dialect
                #:dialect-forms
                #:default-dialect
                #:scan-text
                #:*dialect*)
  (:import-from :clide/sexp/forms
                #:lookup-form
                #:form-role
                #:form-kind
                #:form-shape
                #:form-lambda-keys
                #:form-slot-keys)
  (:export #:tokenize
           #:token-start
           #:token-end
           #:token-type)
  ;; The hooks of a dialect
  (:export #:spelling-type
           #:lambda-list-keyword-p
           #:symbol-prefix-end
           #:strip-prefix
           #:special-symbol
           #:skipped-type
           #:head-form
           #:walk-dispatch
           #:quote-mode
           #:walk-binder
           #:walk-definition
           #:walk-shape
           #:walk-name-option
           #:walk-specializer)
  ;; What the hooks of a dialect walk with
  (:export #:*text*
           #:*quoted*
           #:*locals*
           #:emit
           #:emit-node
           #:emit-symbol
           #:text-of
           #:code-children
           #:symbol-node-p
           #:variable-node-p
           #:list-node-p
           #:bare-name
           #:trim-end
           #:bind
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
           #:binding-names
           #:plain-names)
  (:documentation "Color tokens for Lisp source text, from the reader.

TOKENIZE says what each part of a text is: a comment, a string, a
definition and the name it defines, a parameter and where it is used,
the head of a call.  The types are the names of the semantic tokens
jekyl legends; the text is not evaluated and no image is asked.

The walk is the same for every dialect.  What a dialect spells its own
way, or does with a form of its own, is a method on one of the hooks,
which the dialect defines in its own arm."))

(in-package :clide/sexp/tokens)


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
  (string-downcase (strip-prefix *dialect* (text-of node))))


;;; Hooks
;;;
;;; What differs from one dialect to the next.  The methods here are for
;;; every dialect; a dialect adds its own methods in its own arm.

(defgeneric spelling-type (dialect lower)
  (:documentation "Return the token type the name LOWER, lower case and
without a package, has by its spelling alone, as a constant, or NIL.")
  (:method ((dialect dialect) lower)
    (declare (ignore lower))
    nil))

(defgeneric lambda-list-keyword-p (dialect lower)
  (:documentation "True when the name LOWER, lower case and without a
package, is a word of a lambda list that is no parameter, as &optional.")
  (:method ((dialect dialect) lower)
    (declare (ignore lower))
    nil))

(defgeneric symbol-prefix-end (dialect name)
  (:documentation "Return where the package prefix of the symbol NAME
ends, or NIL when it has none.")
  (:method ((dialect dialect) name)
    (declare (ignore name))
    nil))

(defgeneric strip-prefix (dialect name)
  (:documentation "Return the symbol NAME without its package prefix.")
  (:method ((dialect dialect) name)
    name))

(defgeneric special-symbol (dialect node text)
  (:documentation "Record the symbol NODE, written TEXT, when its
spelling makes it a kind of symbol of its own, and return true.")
  (:method ((dialect dialect) node text)
    (declare (ignore node text))
    nil))

(defgeneric skipped-type (dialect first second)
  (:documentation "Return the token type of skipped input that begins
with the characters FIRST and SECOND, the latter possibly NIL, or NIL
when it is no comment.")
  (:method ((dialect dialect) first second)
    (cond ((char= first #\;) "comment")
          ((and (char= first #\#) (eql second #\|)) "blockComment"))))

(defgeneric head-form (dialect text)
  (:documentation "Return what the table of DIALECT knows of the form
written TEXT, or NIL.")
  (:method ((dialect dialect) text)
    (let ((table (dialect-forms dialect)))
      (and table (lookup-form table text)))))

(defgeneric walk-dispatch (dialect node)
  (:documentation "Walk NODE, a form that begins with #, a reader macro
of DIALECT.")
  (:method ((dialect dialect) node)
    (walk-skipped-children node)
    (let* ((start (node-start node))
           (children (code-children node))
           (prefix-end (if children
                           (node-start (first children))
                           (node-end node))))
      (emit start (trim-end start prefix-end) "readerMacro")
      (let ((*quoted* t))
        (walk-all children)))))

(defgeneric quote-mode (dialect node)
  (:documentation "Say how to walk what the quote NODE, a prefix and the
form it quotes, holds: :data as the form after ' does, :code as the one
after a comma does, or :function as the one after #' does.")
  (:method ((dialect dialect) node)
    (case (char *text* (node-start node))
      (#\# :function)
      (#\, :code)
      (t :data))))

(defgeneric walk-definition (dialect head parts form)
  (:documentation "Walk a definition form: HEAD, the node of defun or
the like, PARTS, the nodes after it, and FORM, what the table says of it.
The default is the way the names of Common Lisp are written."))

(defgeneric walk-binder (dialect shape parts)
  (:documentation "Walk PARTS, the nodes after the head of a binding
form of SHAPE, which the forms table names.  See binding forms."))

(defgeneric walk-shape (dialect shape parts form)
  (:documentation "Walk PARTS, the nodes after the name of a definition
form of SHAPE, which the forms table names; FORM is what it says of it."))

(defgeneric walk-name-option (dialect shape option form)
  (:documentation "Walk OPTION, one of the items that follow the name of
a definition when the name is written as a list, as (defstruct (point
...)).  The default is data.")
  (:method ((dialect dialect) shape option form)
    (declare (ignore shape form))
    (walk-datum option)))

(defgeneric walk-specializer (dialect node)
  (:documentation "Walk NODE, the specializer of a parameter.  The
default is data.")
  (:method ((dialect dialect) node)
    (walk-datum node)))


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
  "Record NODE, input the reader skipped: a comment, or whatever else the
dialect says is one.  Anything else, as a stray parenthesis, is left."
  (let* ((start (node-start node))
         (end (trim-end start (node-end node)))
         (first (char *text* start))
         (second (and (< (1+ start) (length *text*))
                      (char *text* (1+ start))))
         (type (skipped-type *dialect* first second)))
    (when type
      (emit start end type))))

(defun walk-skipped-children (node)
  "Record the comments among the children of NODE."
  (dolist (child (node-children node))
    (when (eq :skipped (node-kind child))
      (walk-skipped child))))


;;; Atoms

(defun emit-symbol (node type)
  "Record the symbol NODE as TYPE, its package prefix, if any, as a
namespace."
  (let* ((text (text-of node))
         (colon (symbol-prefix-end *dialect* text))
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
          ((special-symbol *dialect* node text))
          (t
           (let* ((lower (bare-name node))
                  (local (and (not *quoted*)
                              (cdr (assoc lower *locals*
                                          :test #'string=))))
                  (type (or (spelling-type *dialect* lower) local)))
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

(defun walk-quote (node)
  "Walk NODE, a quoted form: 'x `x ,x ,@x or #'x, or the like in the
dialect."
  (walk-skipped-children node)
  (let* ((start (node-start node))
         (child (first (code-children node)))
         (prefix-end (if child (node-start child) (node-end node))))
    (ecase (quote-mode *dialect* node)
      (:function
       (emit start prefix-end "functionQuote")
       (when child
         (if (symbol-node-p child)
             (unless (eq :keyword (node-kind child))
               (emit-symbol child "functionCall"))
             (walk-code child))))
      (:code
       (emit start prefix-end "quote")
       (when child (walk-code child)))
      (:data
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
    (:dispatch (walk-dispatch *dialect* node))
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
                        (cond ((lambda-list-keyword-p *dialect*
                                                      (bare-name item))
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
                                   (walk-specializer *dialect* (second parts)))
                                 (walk-datum-all (cddr parts)))
                                ((and parts (variable-node-p (first parts)))
                                 (push (bound (first parts) "parameter")
                                       names)
                                 (dolist (part (rest parts))
                                   (if (variable-node-p part)
                                       (push (bound part "parameter") names)
                                       (walk-code part))))
                                (t (walk-all parts)))))
                       ((and (eq :keyword (node-kind item))
                             (lambda-list-keyword-p *dialect*
                                                    (bare-name item)))
                        (setf specialized nil)
                        (emit-node item "lambdaKeyword"))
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

(defun walk-names (parts)
  "Shape :names: (name...) body, as with-gensyms."
  (cond ((list-node-p (first parts))
         (walk-body (rest parts) (plain-names (first parts))))
        (t (walk-all parts))))

(defmethod walk-binder ((dialect dialect) (shape (eql :let)) parts)
  "Walk PARTS as the shape :let."
  (walk-let parts))

(defmethod walk-binder ((dialect dialect) (shape (eql :simple)) parts)
  "Walk PARTS as the shape :simple."
  (walk-simple parts))

(defmethod walk-binder ((dialect dialect) (shape (eql :values)) parts)
  "Walk PARTS as the shape :values."
  (walk-values parts))

(defmethod walk-binder ((dialect dialect) (shape (eql :destructure)) parts)
  "Walk PARTS as the shape :destructure."
  (walk-destructure parts))

(defmethod walk-binder ((dialect dialect) (shape (eql :lambda)) parts)
  "Walk PARTS as the shape :lambda."
  (walk-lambda parts))

(defmethod walk-binder ((dialect dialect) (shape (eql :functions)) parts)
  "Walk PARTS as the shape :functions."
  (walk-functions parts nil))

(defmethod walk-binder ((dialect dialect) (shape (eql :recursive)) parts)
  "Walk PARTS as the shape :recursive."
  (walk-functions parts t))

(defmethod walk-binder ((dialect dialect) (shape (eql :do)) parts)
  "Walk PARTS as the shape :do."
  (walk-do parts))

(defmethod walk-binder ((dialect dialect) (shape (eql :names)) parts)
  "Walk PARTS as the shape :names."
  (walk-names parts))


;;; Definitions

(defun walk-datum-all (nodes)
  "Walk NODES as data."
  (dolist (node nodes)
    (walk-datum node)))

(defun walk-lambda-list-shape (parts specialized)
  "Walk PARTS, what follows the name of a definition with a lambda list:
any qualifiers, the lambda list and the body.  When SPECIALIZED, a
required parameter may be a list of the name and a specializer."
  (let ((list (find :list parts :key #'node-kind)))
    (if list
        (let ((before (subseq parts 0 (position list parts)))
              (after (rest (member list parts))))
          (walk-datum-all before)
          (walk-body after (lambda-list-names list specialized)))
        (walk-all parts))))

(defmethod walk-shape ((dialect dialect) (shape (eql :lambda-list))
                       parts form)
  "Walk PARTS as a lambda list, then code."
  (declare (ignore form))
  (walk-lambda-list-shape parts nil))

(defmethod walk-shape ((dialect dialect) (shape (eql :method)) parts form)
  "Walk PARTS as :lambda-list, but a parameter may be specialized."
  (declare (ignore form))
  (walk-lambda-list-shape parts t))

(defmethod walk-shape ((dialect dialect) (shape (eql :code)) parts form)
  "Walk PARTS as code."
  (declare (ignore form))
  (walk-all parts))

(defmethod walk-shape ((dialect dialect) (shape (eql :data)) parts form)
  "Walk PARTS as data."
  (declare (ignore form))
  (walk-datum-all parts))

(defmethod walk-definition ((dialect dialect) head parts form)
  "Walk a definition form by the table: a name, then what the shape
says."
  (let ((kind (form-kind form))
        (shape (form-shape form)))
    (emit-symbol head (ecase kind
                        (:function "definer")
                        (:variable "definerVariable")
                        ((:type :package) "definerType")))
    (let* ((name (first parts))
           (name-type (ecase kind
                        (:function "functionName")
                        (:variable "variableName")
                        (:type "typeName")
                        (:package (if (and name
                                           (eq :keyword (node-kind name)))
                                      "packageNameKeyword"
                                      "packageName"))))
           (rest (rest parts)))
      (when name
        (cond ((symbol-node-p name)
               (emit-symbol name name-type))
              ((list-node-p name)
               (walk-skipped-children name)
               (let ((inside (code-children name)))
                 (cond ((eq kind :function)
                        (emit-node name name-type))
                       ((and inside (symbol-node-p (first inside)))
                        (emit-symbol (first inside) name-type)
                        (dolist (option (rest inside))
                          (walk-name-option *dialect* shape option
                                            form)))))))
        (walk-shape *dialect* shape rest form)))))

;;; Calls

(defun walk-head (head)
  "Record HEAD, the symbol that begins a call: a local function when one
is in scope, else a function call, unless its spelling says otherwise."
  (let* ((lower (bare-name head))
         (type (or (spelling-type *dialect* lower)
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
                  (form (and (not (member (bare-name head) *local-functions*
                                          :test #'string=))
                             (head-form *dialect* text))))
             (case (and form (form-role form))
               (:definer (walk-definition *dialect* head parts form))
               (:binder
                (emit-symbol head "special")
                (walk-binder *dialect* (form-shape form) parts))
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

(defun tokenize (text &key (dialect (default-dialect))
                        (features *features*))
  "Return the color tokens of TEXT, as a list of TOKENs in order, with
offsets counted in UTF-16 code units.  DIALECT says how TEXT is written,
by default the one registered as the default.  FEATURES decide #+ and #-
for a dialect that has them."
  (let ((*dialect* dialect)
        (*text* text)
        (*tokens* '())
        (*quoted* nil)
        (*locals* '())
        (*local-functions* '())
        (units (utf16-offsets text)))
    (walk-all (scan-text dialect text :features features))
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
