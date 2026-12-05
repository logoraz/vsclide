(defpackage :clide/extension/hooks
  (:use :cl)
  (:import-from :bordeaux-threads-2
                #:make-lock
                #:with-lock-held)
  (:export #:event
           #:event-ide
           #:connect-event
           #:disconnect-event
           #:event-reason
           #:save-event
           #:event-path
           #:eval-event
           #:event-code
           #:event-package
           #:event-ok
           #:event-value
           #:event-output
           #:hook
           #:hook-name
           #:hook-event-type
           #:hook-function
           #:hook-description
           #:define-hook
           #:register-hook
           #:find-hook
           #:list-hooks
           #:hooks-for)
  (:documentation "Hooks: what the user's config runs when something
happens.

What happens is an event, an instance of a subclass of EVENT, so a hook
on a class sees the events of its subclasses too.  A hook is a name, the
class of the events it wants and a function.  DEFINE-HOOK writes one
into the table; firing them is in hook-runner.lisp."))

(in-package :clide/extension/hooks)


;;; Events

(defclass event ()
  ((ide :initarg :ide :initform nil :reader event-ide))
  (:documentation "Something that happened.  IDE is the slynk
connection it concerns, or NIL when there is none."))

(defclass connect-event (event) ()
  (:documentation "A connection to slynk was made."))

(defclass disconnect-event (event)
  ((reason :initarg :reason :initform nil :reader event-reason))
  (:documentation "A connection to slynk ended, for REASON, a string."))

(defclass save-event (event)
  ((path :initarg :path :reader event-path))
  (:documentation "The editor saved the file PATH."))

(defclass eval-event (event)
  ((code :initarg :code :reader event-code)
   (package :initarg :package :initform nil :reader event-package)
   (ok :initarg :ok :initform nil :reader event-ok)
   (value :initarg :value :initform nil :reader event-value)
   (output :initarg :output :initform nil :reader event-output))
  (:documentation "Code was evaluated in the image: the CODE, the
PACKAGE it was read in or NIL, whether it went well (OK), and the
printed VALUE or error message and the OUTPUT, strings or NIL."))

(defmethod print-object ((event event) stream)
  (print-unreadable-object (event stream :type t)))


;;; Hooks

(defclass hook ()
  ((name :initarg :name :reader hook-name)
   (event-type :initarg :event-type :reader hook-event-type)
   (function :initarg :function :reader hook-function)
   (description :initarg :description :initform nil
                :reader hook-description))
  (:documentation "A NAME, which is lower case and unique, the class
EVENT-TYPE of the events it wants, and the FUNCTION to call with one."))

(defmethod print-object ((hook hook) stream)
  (print-unreadable-object (hook stream :type t)
    (format stream "~a on ~(~a~)" (hook-name hook)
            (hook-event-type hook))))

(defvar *hooks* '()
  "The hooks known, in the order they were first defined.")

(defvar *lock* (make-lock :name "clide-hooks")
  "Held while *HOOKS* is read or changed: the config can load again
while an event fires.")

(defun register-hook (hook)
  "Make HOOK known under its name, in the place of any hook with that
name, or last, and return it."
  (with-lock-held (*lock*)
    (let ((old (position (hook-name hook) *hooks*
                         :key #'hook-name :test #'string=)))
      (if old
          (setf *hooks* (append (subseq *hooks* 0 old)
                                (list hook)
                                (subseq *hooks* (1+ old))))
          (setf *hooks* (append *hooks* (list hook)))))
    hook))

(defun find-hook (name)
  "Return the hook called NAME, or NIL."
  (with-lock-held (*lock*)
    (find name *hooks* :key #'hook-name :test #'string=)))

(defun list-hooks ()
  "Return the hooks known, in order."
  (with-lock-held (*lock*)
    (copy-list *hooks*)))

(defun hooks-for (event)
  "Return the hooks that want EVENT, in order.  A hook whose class is
not known is passed over."
  (remove-if-not (lambda (hook)
                   (handler-case (typep event (hook-event-type hook))
                     (error () nil)))
                 (list-hooks)))

(defmacro define-hook (name event-type (&optional variable) &body body)
  "Define the hook NAME, which runs BODY, with VARIABLE, if given,
bound to the event, for each event that is an EVENT-TYPE, a class.  The
first form of BODY, a string with more forms after it, is its
description.  Defining a name again replaces the hook."
  (check-type name symbol)
  (check-type event-type symbol)
  (check-type variable (or null symbol))
  (let ((event (or variable (gensym "EVENT")))
        (description (and (stringp (first body)) (rest body)
                          (first body))))
    `(progn
       (register-hook
        (make-instance 'hook
                       :name ,(string-downcase (symbol-name name))
                       :event-type ',event-type
                       :description ,description
                       :function (lambda (,event)
                                   ,@(unless variable
                                       `((declare (ignore ,event))))
                                   ,@body)))
       ',name)))
