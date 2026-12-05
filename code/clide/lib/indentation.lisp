(defpackage :clide/lib/indentation
  (:use :cl)
  (:import-from :bordeaux-threads
                #:make-lock
                #:with-lock-held)
  (:export #:indentation-spec-p
           #:register-indentation
           #:find-indentation
           #:list-indentations
           #:define-indentation)
  (:documentation "Indentation rules the user's config adds, to be
read by the editor over the rules of the running Lisp and over its own
table.  DEFINE-INDENTATION writes an entry of the table, so nothing is
evaluated and no macro has to be loaded."))

(in-package :clide/lib/indentation)


;;; Code:
;;;
;;; A spec says how the lines of a call to one operator are indented, in
;;; the format slynk sends for the macros it finds in an image: a number,
;;; a string or a symbol such as &body, NIL, or a list of specs.

(defvar *rules* (make-hash-table :test 'equal)
  "The specs known, by the lower case name of the operator.")

(defvar *lock* (make-lock "clide-indentations")
  "Held while *RULES* is read or changed: the config can load again
while the editor asks for the list.")

(defun indentation-spec-p (spec)
  "Return true when SPEC is a number, a string, a symbol, NIL or a
proper list of these."
  (typecase spec
    ((or number string symbol) t)
    (cons (and (listp (cdr (last spec)))
               (null (cdr (last spec)))
               (every #'indentation-spec-p spec)))
    (t nil)))

(defun operator-name (name)
  "Return NAME, a symbol or a string, as the lower case name of an
operator, without a package prefix."
  (let* ((text (string-downcase (string name)))
         (colon (position #\: text :from-end t)))
    (if colon (subseq text (1+ colon)) text)))

(defun register-indentation (name spec)
  "Make SPEC the rule for the operator NAME, in place of any other, and
return NAME as the table knows it.  Signal an error when SPEC is not
one."
  (unless (indentation-spec-p spec)
    (error "~s is not an indentation spec." spec))
  (let ((key (operator-name name)))
    (with-lock-held (*lock*)
      (setf (gethash key *rules*) spec))
    key))

(defun find-indentation (name)
  "Return the spec for the operator NAME, and true when there is one."
  (with-lock-held (*lock*)
    (gethash (operator-name name) *rules*)))

(defun list-indentations ()
  "Return the rules known as (NAME . SPEC) conses, in the order of the
names."
  (with-lock-held (*lock*)
    (sort (loop :for name :being :the :hash-keys :of *rules*
                  :using (hash-value spec)
                :collect (cons name spec))
          #'string< :key #'car)))

(defmacro define-indentation (name spec)
  "Set how calls to the operator NAME are indented to SPEC, which is
not evaluated.  NAME is a symbol or a string; case and a package
prefix do not matter.  A spec is a number, a string or symbol such as
&body, NIL, or a list of these:

  (define-indentation with-locutus (4 &body))"
  `(register-indentation ',name ',spec))
