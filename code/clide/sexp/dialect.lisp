(defpackage :clide/sexp/dialect
  (:use :cl)
  (:export #:dialect
           #:dialect-name
           #:dialect-language-ids
           #:dialect-forms
           #:*dialect*
           #:register-dialect
           #:find-dialect
           #:default-dialect
           #:scan-text)
  (:documentation "The dialects of Lisp that sexp knows, and how to find
one.

A dialect is a class, so each arm that reads one defines its subclass,
makes one instance, and REGISTERs it.  What a dialect does differently
is a method on it: SCAN-TEXT here, and the hooks that tokens.lisp,
paredit.lisp and document.lisp name."))

(in-package :clide/sexp/dialect)


;;; Code:

(defclass dialect ()
  ((name :initarg :name :reader dialect-name)
   (language-ids :initarg :language-ids :initform '()
                 :reader dialect-language-ids)
   (forms :initarg :forms :initform nil :reader dialect-forms))
  (:documentation "A dialect of Lisp: its NAME, the editor LANGUAGE-IDS
it covers, as \"commonlisp\", and its table of FORMS."))

(defvar *dialect* nil
  "The dialect of the text in hand, while a request is handled.")

(defvar *dialects* '()
  "The dialects registered, newest first.")

(defvar *default* nil
  "The dialect that answers when a request names none.")

(defgeneric scan-text (dialect text &key features)
  (:documentation "Scan TEXT as DIALECT writes it.  Answer the top-level
nodes and the problems met, as two values; see clide/sexp/node.  A
dialect with no feature expressions ignores FEATURES."))

(defun register-dialect (dialect &key default)
  "Make DIALECT known, in place of one of its name.  With DEFAULT it
answers when a request names no language.  Return it."
  (setf *dialects* (cons dialect
                         (remove (dialect-name dialect) *dialects*
                                 :key #'dialect-name :test #'string=)))
  (when default
    (setf *default* dialect))
  dialect)

(defun find-dialect (language-id)
  "Return the dialect that covers the editor LANGUAGE-ID, or NIL."
  (find-if (lambda (dialect)
             (member language-id (dialect-language-ids dialect)
                     :test #'string=))
           *dialects*))

(defun default-dialect ()
  "Return the dialect that answers when a request names none."
  (or *default* (error "No dialect has been registered as the default.")))
