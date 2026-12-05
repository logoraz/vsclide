(defpackage :clide/reader/reader
  (:use :cl)
  (:import-from :eclector.parse-result
                #:parse-result-client
                #:make-expression-result
                #:make-skipped-input-result)
  (:import-from :eclector.reader
                #:interpret-symbol
                #:state-value
                #:recover)
  ;; Nodes
  (:export #:node
           #:node-kind
           #:node-start
           #:node-end
           #:node-children
           #:node-detail)
  ;; API
  (:export #:scan
           #:problem-position
           #:problem-kind)
  (:documentation "Structural scan of Lisp source text using Eclector.

SCAN reads text the way a Lisp reader would, but never interns a
symbol, never evaluates anything, and survives incomplete input. It
answers with a tree of NODEs carrying character ranges, so callers can
tell forms, strings, comments and skipped #+/#- branches apart without
a running Lisp."))

(in-package :clide/reader/reader)


;;; Code:

(defstruct (node (:constructor make-node (kind start end children detail)))
  "A span of source text.

KIND is one of :list :vector :string :character :number :keyword
:symbol :quote :dispatch :skipped. START and END are character offsets
into the scanned text, END exclusive. CHILDREN holds the nested nodes
in source order, skipped input included. DETAIL is the reason for a
:skipped node and NIL otherwise."
  (kind nil :read-only t)
  (start 0 :read-only t)
  (end 0 :read-only t)
  (children '() :read-only t)
  (detail nil :read-only t))

(defstruct (problem (:constructor make-problem (position kind)))
  "Something the reader could not accept, with where and what."
  (position 0 :read-only t)
  (kind nil :read-only t))

(defclass scan-client (parse-result-client)
  ((text :initarg :text :reader client-text))
  (:documentation "Eclector client that builds NODEs and never interns."))

(defun classify (text start result)
  "Return the node kind of RESULT, read from TEXT at START."
  (let ((first (char text start)))
    (cond ((char= first #\() :list)
          ((char= first #\") :string)
          ((characterp result) :character)
          ((numberp result) :number)
          ((vectorp result) :vector)
          ((find first "'`,") :quote)
          ((and (char= first #\#) (< (1+ start) (length text)))
           (case (char text (1+ start))
             (#\' :quote)
             (#\: :symbol)
             (t :dispatch)))
          ((char= first #\:) :keyword)
          (t :symbol))))

(defun keyword-context-p (client package-indicator)
  "True when a symbol read under PACKAGE-INDICATOR belongs to KEYWORD.

That is a :KEYWORD indicator, or an unqualified symbol while the
reader's package is KEYWORD, as it is inside a #+ or #- expression."
  (or (eq package-indicator :keyword)
      (and (eq package-indicator :current)
           (let ((package (state-value client '*package*)))
             (eq (find-package package) (find-package :keyword))))))

(defmethod interpret-symbol ((client scan-client) input-stream
                             package-indicator symbol-name internp)
  "Answer an existing keyword, else an uninterned symbol; intern nothing."
  (declare (ignore input-stream internp))
  (or (and (keyword-context-p client package-indicator)
           (find-symbol symbol-name :keyword))
      (make-symbol symbol-name)))

(defmethod make-expression-result ((client scan-client)
                                   result children source)
  "Build a node for a form that spans SOURCE."
  (destructuring-bind (start . end) source
    (make-node (classify (client-text client) start result)
               start end
               (remove-if-not #'node-p children)
               nil)))

(defmethod make-skipped-input-result ((client scan-client) stream
                                      reason children source)
  "Build a :skipped node for a comment or a suppressed form."
  (declare (ignore stream))
  (destructuring-bind (start . end) source
    (make-node :skipped start end
               (remove-if-not #'node-p children)
               reason)))

(defun problem-kind-of (condition)
  "Name the CONDITION as a keyword, like :END-OF-FILE."
  (intern (string (type-of condition)) :keyword))

(defun scan (text &key (features *features*))
  "Scan TEXT, answer its top-level nodes and the problems met.

Reading is tolerant: an unterminated list ends at the end of TEXT, an
unknown package prefix reads as a plain symbol, and a form the reader
rejects is stepped over one character at a time. #+ and #- are
decided against FEATURES, the keywords of the target Lisp, and the
branch not taken comes back as a :skipped node. Nothing is
evaluated, so #. is a problem, not an escape hatch."
  (let ((client (make-instance 'scan-client :text text))
        (nodes '())
        (problems '())
        (*features* features)
        (*read-eval* nil))
    (with-input-from-string (stream text)
      (loop
        (let ((before (file-position stream)))
          (multiple-value-bind (result orphans)
              (handler-case
                  (handler-bind
                      ((error
                         (lambda (condition)
                           (let ((restart (find-restart 'recover)))
                             (push (make-problem (file-position stream)
                                                 (problem-kind-of condition))
                                   problems)
                             (when restart
                               (invoke-restart restart))))))
                    (eclector.parse-result:read client stream nil stream))
                (error ()
                  (values nil '())))
            (dolist (orphan orphans)
              (push orphan nodes))
            (cond ((eq result stream)
                   (return))
                  ((node-p result)
                   (push result nodes))
                  ((= (file-position stream) before)
                   ;; no progress: step over one character
                   (unless (read-char stream nil nil)
                     (return))))))))
    (values (sort nodes #'< :key #'node-start)
            (nreverse problems))))
