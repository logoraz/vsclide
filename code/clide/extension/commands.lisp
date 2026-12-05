(defpackage :clide/extension/commands
  (:use :cl)
  (:import-from :bordeaux-threads-2
                #:make-lock
                #:with-lock-held)
  (:export #:command
           #:command-name
           #:command-description
           #:run-command
           #:define-command
           #:register-command
           #:find-command
           #:list-commands)
  (:documentation "Commands: what the user's config adds to the
\"VSCLIDE: Run Command\" picker.

A command is an instance of a subclass of COMMAND, and running it is
the generic function RUN-COMMAND.  DEFINE-COMMAND writes both, so a
command reads like a function, and a user who wants more writes
methods: :before, :after or :around a command that is there."))

(in-package :clide/extension/commands)


;;; Code:

(defclass command ()
  ((name :initarg :name :reader command-name)
   (description :initarg :description :initform nil
                :reader command-description))
  (:documentation "What the picker lists: a NAME, which is lower case
and unique, and a DESCRIPTION, a line of text or NIL."))

(defgeneric run-command (command ide)
  (:documentation "Run COMMAND.  IDE is the slynk connection the user
has chosen, or NIL when none is open.  A string it returns is shown to
the user; anything else it returns is not."))

(defmethod print-object ((command command) stream)
  (print-unreadable-object (command stream :type t)
    (format stream "~a" (command-name command))))

(defvar *commands* (make-hash-table :test 'equal)
  "The commands known, by name.")

(defvar *lock* (make-lock :name "clide-commands")
  "Held while *COMMANDS* is read or changed: the config can load again
while the picker asks for the list.")

(defun register-command (command)
  "Make COMMAND known under its name, in place of any with that name,
and return it."
  (with-lock-held (*lock*)
    (setf (gethash (command-name command) *commands*) command)))

(defun find-command (name)
  "Return the command called NAME, or NIL."
  (with-lock-held (*lock*)
    (values (gethash name *commands*))))

(defun list-commands ()
  "Return the commands known, in the order of their names."
  (with-lock-held (*lock*)
    (sort (loop :for command :being :the :hash-values :of *commands*
                :collect command)
          #'string< :key #'command-name)))

(defmacro define-command (name (&optional variable) &body body)
  "Define the command NAME, which runs BODY with VARIABLE, if given,
bound to the connection to slynk, or NIL when there is none.  The
first form of BODY, a string with more forms after it, is the
description the picker shows.  NAME is also the name of the class of
the command, so it must not be a symbol of Common Lisp; methods on
RUN-COMMAND can specialize on it.  A string the body returns is shown
to the user."
  (check-type name symbol)
  (check-type variable (or null symbol))
  (let ((command (gensym "COMMAND"))
        (ide (or variable (gensym "IDE")))
        (description (and (stringp (first body)) (rest body)
                          (first body))))
    `(progn
       (defclass ,name (command) ()
         (:default-initargs
          :name ,(string-downcase (symbol-name name))
          :description ,description))
       (defmethod run-command ((,command ,name) ,ide)
         (declare (ignore ,command ,@(unless variable (list ide))))
         ,@body)
       (register-command (make-instance ',name))
       ',name)))
