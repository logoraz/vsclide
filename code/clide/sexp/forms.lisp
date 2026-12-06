(defpackage :clide/sexp/forms
  (:use :cl)
  (:export #:make-forms-table
           #:add-forms
           #:lookup-form
           #:make-form
           #:form-role
           #:form-kind
           #:form-shape
           #:form-code-keys
           #:form-lambda-keys
           #:form-slot-keys)
  (:documentation "What each form of a dialect does, for the highlighting.

This is the static arm: a table of names, with no reader and no image,
and the one place to say that a macro defines, binds or controls.  The
walker (tokens.lisp) walks the text and asks a table what a head
means; it knows nothing of particular names.  A dialect owns one table;
ADD-FORMS adds to it."))

(in-package :clide/sexp/forms)


;;; Code:
;;;
;;; A form has a ROLE:
;;;
;;;   :special    colors its head, and its body is code
;;;   :data       colors its head, and its body is data (quote, declare)
;;;   :definer    defines something of KIND, :function, :variable, :type
;;;               or :package, and SHAPE says what follows the name:
;;;                 :lambda-list  a lambda list, then code
;;;                 :method       as :lambda-list after any qualifiers,
;;;                               but a required parameter may be a list
;;;                               of the name and its specializer, as
;;;                               defmethod
;;;                 :code         code
;;;                 :data         data, as in defpackage
;;;                 :struct       slot...; each (name default option...),
;;;                               the default code, as defstruct; an
;;;                               option of the name that begins with one
;;;                               of the LAMBDA-KEYS of the form has a
;;;                               lambda list as its third element, as
;;;                               :constructor; one that begins with
;;;                               one of the SLOT-KEYS has slots after
;;;                               the name, as :include
;;;                 :class        (supers) (slot...) option..., as defclass;
;;;                               data, but for the form after a keyword
;;;                               in the CODE-KEYS of the form, in a slot,
;;;                               and the arguments of an option that
;;;                               begins with one, as :initform, :report
;;;   :binder    binds names for its body, and SHAPE says how:
;;;                 :let          ((var init)...) body
;;;                 :simple       (var form...) body, as dolist
;;;                 :values       (var...) form body, as multiple-value-bind
;;;                 :destructure  lambda-list form body
;;;                 :lambda       lambda-list body
;;;                 :functions    ((name lambda-list body...)...) body
;;;                 :recursive    as :functions, the names in scope inside
;;;                 :do           ((var init step)...) (test result...) body
;;;                 :clauses      form (name (var...) body...)..., as
;;;                               handler-case
;;;                 :handlers     ((type form)...) body, as handler-bind
;;;                 :names        (name...) body, as with-gensyms
;;;                 :loop         the clauses of loop
;;;
;;; Which shapes mean something is up to the dialect: tokens.lisp knows
;;; the ones every dialect shares and a dialect adds its own.

(defclass form ()
  ((role :initarg :role :initform nil :reader form-role)
   (kind :initarg :kind :initform nil :reader form-kind)
   (shape :initarg :shape :initform nil :reader form-shape)
   (code-keys :initarg :code-keys :initform '() :reader form-code-keys)
   (lambda-keys :initarg :lambda-keys :initform '()
                :reader form-lambda-keys)
   (slot-keys :initarg :slot-keys :initform '() :reader form-slot-keys))
  (:documentation "What a form does: its ROLE, the KIND of a definer,
its SHAPE, the CODE-KEYS of a :class and the LAMBDA-KEYS and SLOT-KEYS of
a :struct, keywords written in lower case."))

(defmethod print-object ((form form) stream)
  (print-unreadable-object (form stream :type t)
    (format stream "~s ~s ~s" (form-role form) (form-kind form)
            (form-shape form))))

(defun make-form (role kind shape &optional code-keys lambda-keys
                                    slot-keys)
  "Return a form of ROLE, KIND and SHAPE, with the keys given."
  (make-instance 'form :role role :kind kind :shape shape
                       :code-keys code-keys :lambda-keys lambda-keys
                       :slot-keys slot-keys))

(defstruct (forms-table (:constructor make-forms-table (&key strip fallback)))
  "The forms of a dialect, by lower case name.  STRIP is a function that
takes off what is no part of the name, as a package prefix; FALLBACK is
one that answers, from a lower case name the table lacks, a form or NIL."
  (hash (make-hash-table :test 'equal) :read-only t)
  (strip #'identity :read-only t)
  (fallback nil :read-only t))

(defun add-forms (table role names &key kind shape code-keys lambda-keys
                                     slot-keys)
  "Say in TABLE that each of NAMES, strings, is a form of ROLE.  A later
definition of a name replaces an earlier one."
  (dolist (name names)
    (setf (gethash (string-downcase name) (forms-table-hash table))
          (make-form role kind shape
                     (mapcar #'string-downcase code-keys)
                     (mapcar #'string-downcase lambda-keys)
                     (mapcar #'string-downcase slot-keys)))))

(defun lookup-form (table name)
  "Return what TABLE knows of the form NAME, written with any case, or
what its fallback makes of it, or NIL."
  (let ((lower (string-downcase (funcall (forms-table-strip table) name))))
    (or (values (gethash lower (forms-table-hash table)))
        (let ((fallback (forms-table-fallback table)))
          (and fallback (funcall fallback lower))))))
