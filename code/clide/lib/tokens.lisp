(defpackage :clide/lib/tokens
  (:use :cl)
  (:import-from :clide/lib/reader
                #:scan
                #:node-kind
                #:node-start
                #:node-end
                #:node-children)
  (:import-from :clide/lib/lexicon
                #:special-form-name-p
                #:standard-macro-p
                #:definer-kind
                #:lambda-keyword-p
                #:loop-keyword-p
                #:strip-package)
  (:export #:tokenize
           #:token-start
           #:token-end
           #:token-type)
  (:documentation "Colour tokens for Lisp source text, from the reader.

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

(defun lambda-list-names (node)
  "Record the lambda list NODE: its parameters, its keywords and the
code of its defaults.  Return the names bound, as an alist of name and
token type for *LOCALS*."
  (let ((names '()))
    (labels ((visit (list)
               (walk-skipped-children list)
               (dolist (item (code-children list))
                 (cond ((and (symbol-node-p item)
                             (not (eq :keyword (node-kind item))))
                        (let ((lower (bare-name item)))
                          (if (lambda-keyword-p lower)
                              (emit-node item "lambdaKeyword")
                              (push (cons (bind item "parameter") "parameter")
                                    names))))
                       ((eq :list (node-kind item))
                        (let ((parts (code-children item)))
                          (cond ((and parts (eq :list (node-kind
                                                       (first parts))))
                                 (visit (first parts))
                                 (walk-all (rest parts)))
                                ((and parts (symbol-node-p (first parts))
                                      (not (eq :keyword
                                               (node-kind (first parts)))))
                                 (push (cons (bind (first parts) "parameter")
                                             "parameter")
                                       names)
                                 (dolist (part (rest parts))
                                   (if (symbol-node-p part)
                                       (push (cons (bind part "parameter")
                                                   "parameter")
                                             names)
                                       (walk-code part))))
                                (t (walk-all parts)))))
                       (t (walk-code item))))))
      (visit node))
    names))

(defun binding-names (node)
  "Record the binding list NODE of a let: variables and their forms.
Return the names bound, as for LAMBDA-LIST-NAMES."
  (let ((names '()))
    (walk-skipped-children node)
    (dolist (item (code-children node))
      (cond ((and (symbol-node-p item)
                  (not (eq :keyword (node-kind item))))
             (push (cons (bind item "localVariable") "localVariable") names))
            ((eq :list (node-kind item))
             (walk-skipped-children item)
             (let ((parts (code-children item)))
               (when (and parts (symbol-node-p (first parts)))
                 (push (cons (bind (first parts) "localVariable")
                             "localVariable")
                       names))
               (walk-all (rest parts))))))
    names))

(defun walk-body (nodes names)
  "Walk NODES as code with NAMES in scope as well."
  (let ((*locals* (append names *locals*)))
    (walk-all nodes)))


;;; Calls

(defun walk-let (parts)
  "Walk the let or let* form with PARTS, the nodes after its head."
  (let ((bindings (first parts)))
    (cond ((and bindings (eq :list (node-kind bindings)))
           (walk-body (rest parts) (binding-names bindings)))
          (t (walk-all parts)))))

(defun walk-simple-binder (parts)
  "Walk dolist and dotimes: PARTS is ((var form...) body...)."
  (let ((spec (first parts)))
    (cond ((and spec (eq :list (node-kind spec)))
           (walk-skipped-children spec)
           (let* ((items (code-children spec))
                  (var (first items))
                  (names (and var (symbol-node-p var)
                              (list (cons (bind var "localVariable")
                                          "localVariable")))))
             (walk-all (rest items))
             (walk-body (rest parts) names)))
          (t (walk-all parts)))))

(defun walk-multiple-value-bind (parts)
  "Walk multiple-value-bind: PARTS is ((var...) form body...)."
  (let ((vars (first parts)))
    (cond ((and vars (eq :list (node-kind vars)))
           (let ((names (binding-names vars)))
             (walk-all (list (second parts)))
             (walk-body (cddr parts) names)))
          (t (walk-all parts)))))

(defun walk-destructuring-bind (parts)
  "Walk destructuring-bind: PARTS is (lambda-list form body...)."
  (let ((list (first parts)))
    (cond ((and list (eq :list (node-kind list)))
           (let ((names (lambda-list-names list)))
             (walk-all (list (second parts)))
             (walk-body (cddr parts) names)))
          (t (walk-all parts)))))

(defun walk-lambda (parts)
  "Walk lambda: PARTS is (lambda-list body...)."
  (let ((list (first parts)))
    (cond ((and list (eq :list (node-kind list)))
           (walk-body (rest parts) (lambda-list-names list)))
          (t (walk-all parts)))))

(defun walk-loop (parts)
  "Walk the body of loop, whose own words are keywords."
  (dolist (part parts)
    (if (and (symbol-node-p part)
             (not (eq :keyword (node-kind part)))
             (loop-keyword-p (text-of part)))
        (emit-node part "special")
        (walk part))))

(defun walk-definition (head parts kind)
  "Walk a definition form: HEAD, the node of defun or the like, and
PARTS, the nodes after it.  KIND is what it defines."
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
             (emit-symbol name name-type))
            ((eq :list (node-kind name))
             (walk-skipped-children name)
             (let ((inside (code-children name)))
               (cond ((eq kind :function)
                      (emit-node name name-type))
                     ((and inside (symbol-node-p (first inside)))
                      (emit-symbol (first inside) name-type)
                      (walk-datum-all (rest inside)))))))
      (case kind
        (:function
         (let ((list (find :list rest :key #'node-kind)))
           (if list
               (let ((before (subseq rest 0 (position list rest)))
                     (after (rest (member list rest))))
                 (walk-datum-all before)
                 (walk-body after (lambda-list-names list)))
               (walk-all rest))))
        (:variable (walk-all rest))
        (t
         (if (and (eq kind :type) (string= "deftype" (bare-name head)))
             (walk-all rest)
             (walk-datum-all rest)))))))

(defun walk-datum-all (nodes)
  "Walk NODES as data."
  (dolist (node nodes)
    (walk-datum node)))

(defun walk-call (node items)
  "Walk the list NODE, whose code is ITEMS, as a call, a binding or
definition form, or a macro use."
  (declare (ignore node))
  (let ((head (first items))
        (parts (rest items)))
    (cond ((null head) nil)
          ((not (eq :symbol (node-kind head)))
           (walk-all items))
          (t
           (let* ((text (text-of head))
                  (lower (bare-name head))
                  (kind (and (not (uninterned-p text))
                             (definer-kind text))))
             (cond (kind (walk-definition head parts kind))
                   ((member lower '("let" "let*") :test #'string=)
                    (emit-symbol head "special")
                    (walk-let parts))
                   ((member lower '("dolist" "dotimes") :test #'string=)
                    (emit-symbol head "special")
                    (walk-simple-binder parts))
                   ((string= lower "multiple-value-bind")
                    (emit-symbol head "special")
                    (walk-multiple-value-bind parts))
                   ((string= lower "destructuring-bind")
                    (emit-symbol head "special")
                    (walk-destructuring-bind parts))
                   ((string= lower "lambda")
                    (emit-symbol head "special")
                    (walk-lambda parts))
                   ((string= lower "loop")
                    (emit-symbol head "special")
                    (walk-loop parts))
                   ((member lower '("quote" "declare") :test #'string=)
                    (emit-symbol head "special")
                    (walk-datum-all parts))
                   ((or (special-form-name-p text) (standard-macro-p text))
                    (emit-symbol head "special")
                    (walk-all parts))
                   (t
                    (walk-head head)
                    (walk-all parts))))))))

(defun walk-head (head)
  "Record HEAD, the symbol that begins a call, as a function call unless
its spelling says otherwise."
  (let* ((lower (bare-name head))
         (type (or (static-type lower) "functionCall")))
    (emit-symbol head type)))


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
  "Return the colour tokens of TEXT, as a list of TOKENs in order, with
offsets counted in UTF-16 code units.  FEATURES decide #+ and #-."
  (let ((*text* text)
        (*tokens* '())
        (*quoted* nil)
        (*locals* '())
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
