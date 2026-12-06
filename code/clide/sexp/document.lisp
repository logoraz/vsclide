(defpackage :clide/sexp/document
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-children)
  (:import-from :clide/sexp/dialect
                #:*dialect*
                #:default-dialect
                #:find-dialect
                #:scan-text)
  (:import-from :clide/sexp/tokens
                #:tokenize
                #:token-start
                #:token-end
                #:token-type)
  (:import-from :clide/sexp/paredit
                #:paredit-edit
                #:paredit-operations)
  (:import-from :clide/base/jsonrpc
                #:raise
                #:+invalid-params+)
  (:import-from :clide/base/server
                #:register-method)
  (:import-from :clide/base/hub
                #:required-string
                #:required-integer
                #:optional-integer
                #:param
                #:json-array)
  (:export #:register-document-methods
           #:document-symbols)
  ;; The hooks of a dialect
  (:export #:definers
           #:plain-name
           #:feature-test-node-p)
  (:documentation "What the text of a Lisp file says, for the editor,
with no image to ask."))

(in-package :clide/sexp/document)


;;; Code:
;;;
;;; The scanner of a dialect tells forms from strings, comments and
;;; skipped #+/#- branches, so the symbols of a file are the ones the
;;; code really uses.  Each request may name the language of its text,
;;; as languageId, "commonlisp"; one that does not is read as the
;;; default dialect.  Requests:
;;;
;;;   document/symbols {text, languageId?, features?}
;;;       {symbols: [{name, kind, count}]}
;;;       The distinct symbols of TEXT in first-seen order, spelled as
;;;       first written.  kind is "keyword" or "symbol", or what a
;;;       definition form made of it: "function", "macro", "generic",
;;;       "variable", "constant", "class" or "type".  count is how often
;;;       it occurs.  FEATURES, an array of names such as "sbcl", decides
;;;       #+ and #-; without it the features of clide's own Lisp do.
;;;   document/tokens {text, languageId?, features?}
;;;       {tokens: [{start, end, type}]}
;;;       What each part of TEXT is, for coloring: offsets in UTF-16
;;;       code units as the editor counts them, in order, apart; type is
;;;       the name of a semantic token such as "comment", "definer",
;;;       "parameter" or "functionCall".  See sexp/tokens.lisp.
;;;   document/paredit {text, languageId?, operation, start, end?}
;;;       {ok: true, edits: [{start, end, text}], start, end}
;;;       or {ok: false, reason}
;;;       Structural editing.  OPERATION names one of the operations of
;;;       sexp/paredit.lisp, such as "slurp-forward"; START and END,
;;;       default START, are the selection in UTF-16 code units.  The
;;;       edits replace the range start to end of TEXT by text, in order
;;;       and apart; start and end of the reply are the selection to
;;;       leave after them.  An operation that cannot be done is no
;;;       error: ok is false and reason says why.

(defgeneric definers (dialect)
  (:documentation "Return the head of each definition form of DIALECT,
lower case, with what it defines: \"function\", \"macro\", \"generic\",
\"variable\", \"constant\", \"class\" or \"type\", as an alist.")
  (:method (dialect)
    (declare (ignore dialect))
    '()))

(defgeneric plain-name (dialect name)
  (:documentation "Return the symbol NAME, as written, without what
only marks it, as #: does in Common Lisp.")
  (:method (dialect name)
    (declare (ignore dialect))
    name))

(defgeneric feature-test-node-p (dialect text node)
  (:documentation "True when the dispatch NODE of TEXT is a feature test,
as #+ or #-, whose first form decides on the rest and is no symbol of
the file.")
  (:method (dialect text node)
    (declare (ignore dialect text node))
    nil))

(defstruct (entry (:constructor make-entry (name kind count)))
  "One distinct symbol of a document."
  name kind count)

(defun symbol-text (text node)
  "Return the name NODE writes in TEXT, without what only marks it, or NIL
for a name too short to be worth offering."
  (let* ((start (node-start node))
         (name (plain-name *dialect* (subseq text start (node-end node)))))
    (and (>= (length name) 2)
         (not (every (lambda (char) (find char "-+.0123456789")) name))
         name)))

(defun symbol-node-p (node)
  "True when NODE is a symbol or a keyword."
  (member (node-kind node) '(:symbol :keyword)))

(defun definition-kind (text node)
  "Return what the list NODE defines, such as \"function\", or NIL when
it is no definition form."
  (let ((head (first (node-children node))))
    (and head
         (eq :symbol (node-kind head))
         (cdr (assoc (string-downcase
                      (subseq text (node-start head) (node-end head)))
                     (definers *dialect*) :test #'string=)))))

(defun definition-name (node)
  "Return the node naming what the definition list NODE defines, or NIL.
A name written as a list, as in (defstruct (point ...)), is its first
element."
  (let ((name (second (remove :skipped (node-children node)
                              :key #'node-kind))))
    (cond ((null name) nil)
          ((symbol-node-p name) name)
          ((eq :list (node-kind name))
           (find-if #'symbol-node-p (node-children name))))))

(defstruct (index (:constructor make-index ()))
  "The symbols met so far: ENTRIES newest first, and TABLE to find one by
its lower case name."
  (table (make-hash-table :test 'equal))
  (entries '()))

(defun note-symbol (index text node kind)
  "Count the occurrence of the symbol NODE in INDEX, and record KIND for
it when it names a definition."
  (let ((name (symbol-text text node)))
    (when name
      (let* ((key (string-downcase name))
             (entry (gethash key (index-table index))))
        (cond (entry
               (incf (entry-count entry))
               (when (and kind (member (entry-kind entry)
                                       '("symbol" "keyword")
                                       :test #'string=))
                 (setf (entry-kind entry) kind)))
              (t
               (let ((entry (make-entry name
                                        (or kind
                                            (if (eq :keyword (node-kind node))
                                                "keyword"
                                                "symbol"))
                                        1)))
                 (setf (gethash key (index-table index)) entry)
                 (push entry (index-entries index)))))))))

(defun walk (index text nodes &optional named)
  "Note the symbols of NODES and of everything inside them in INDEX,
leaving out skipped input and the feature expressions of #+ and #-.
NAMED is (NODE . KIND) when NODE names a definition of that KIND."
  (dolist (node nodes)
    (case (node-kind node)
      (:skipped nil)
      ((:symbol :keyword)
       (note-symbol index text node (and (eq node (car named)) (cdr named))))
      (t
       (let* ((children (node-children node))
              (kind (and (eq :list (node-kind node))
                         (definition-kind text node)))
              (name (and kind (definition-name node))))
         (walk index text
               (if (and (eq :dispatch (node-kind node))
                        (feature-test-node-p *dialect* text node))
                   (rest children)
                   children)
               (if name (cons name kind) named)))))))

(defun document-symbols (text &key (dialect (default-dialect))
                                (features *features*))
  "Return the distinct symbols of TEXT, written in DIALECT, as a list of
(name kind count), in first-seen order.  See the document/symbols
request for the fields."
  (let ((index (make-index))
        (*dialect* dialect))
    (walk index text (scan-text dialect text :features features))
    (mapcar (lambda (entry)
              (list (entry-name entry) (entry-kind entry)
                    (entry-count entry)))
            (reverse (index-entries index)))))

(defun feature-keywords (names)
  "Return the keywords for the strings NAMES; a name no keyword has is
no feature of this Lisp and is left out."
  (loop :for name :in names
        :for keyword := (and (stringp name)
                             (find-symbol (string-upcase name) :keyword))
        :when keyword :collect keyword))

(defun feature-list (params)
  "Return the features of PARAMS as keywords, or :DEFAULT when it names
none."
  (let ((names (param params "features")))
    (if names
        (feature-keywords (coerce names 'list))
        :default)))

(defun dialect-of (params)
  "Return the dialect of the languageId of PARAMS, or the default one
when it names none."
  (let ((id (param params "languageId")))
    (cond ((null id) (default-dialect))
          ((find-dialect id))
          (t (raise +invalid-params+
                    (format nil "No dialect for language ~a." id))))))

(defun tokens-of (params)
  "Handle document/tokens: return the color tokens of the text in
PARAMS."
  (let* ((text (required-string params "text"))
         (dialect (dialect-of params))
         (features (feature-list params))
         (tokens (if (eq features :default)
                     (tokenize text :dialect dialect)
                     (tokenize text :dialect dialect
                                    :features features))))
    (make-object
     "tokens"
     (json-array
      (loop :for token :in tokens
            :collect (make-object "start" (token-start token)
                                  "end" (token-end token)
                                  "type" (token-type token)))))))

(defun symbols-of (params)
  "Handle document/symbols: return the symbols of the text in PARAMS."
  (let* ((text (required-string params "text"))
         (dialect (dialect-of params))
         (names (param params "features"))
         (symbols (if names
                      (document-symbols
                       text :dialect dialect
                            :features (feature-keywords (coerce names 'list)))
                      (document-symbols text :dialect dialect))))
    (make-object
     "symbols"
     (json-array
      (loop :for (name kind count) :in symbols
            :collect (make-object "name" name "kind" kind "count" count))))))

(defun paredit-of (params)
  "Handle document/paredit: do the operation of PARAMS on its text."
  (let* ((text (required-string params "text"))
         (operation (required-string params "operation"))
         (start (required-integer params "start"))
         (end (or (optional-integer params "end") start)))
    (unless (member operation (paredit-operations) :test #'string=)
      (raise +invalid-params+ (format nil "No operation ~a." operation)))
    (multiple-value-bind (edits selection reason)
        (paredit-edit text operation start end :dialect (dialect-of params))
      (if reason
          (make-object "ok" nil "reason" reason)
          (make-object
           "ok" t
           "edits" (json-array
                    (loop :for (from to replacement) :in edits
                          :collect (make-object "start" from
                                                "end" to
                                                "text" replacement)))
           "start" (first selection)
           "end" (second selection))))))


;;; Registration

(defun register-document-methods (server)
  "Register the document methods on SERVER."
  (register-method server "document/symbols" #'symbols-of)
  (register-method server "document/tokens" #'tokens-of)
  (register-method server "document/paredit" #'paredit-of)
  server)
