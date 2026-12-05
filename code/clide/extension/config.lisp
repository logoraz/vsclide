(defpackage :clide/extension/config
  (:use :cl)
  (:import-from :bordeaux-threads-2
                #:make-lock
                #:with-lock-held)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:raise
                #:+invalid-params+)
  (:import-from :clide/extension/user
                #:user-package-name
                #:describe-condition)
  (:import-from :clide/base/server
                #:register-method)
  (:import-from :clide/base/hub
                #:json-array)
  (:export #:load-config
           #:config-state
           #:state-path
           #:state-exists
           #:state-problems
           #:problem-message
           #:problem-line
           #:reload-config
           #:project-file
           #:set-project
           #:reload-project
           #:register-config-methods)
  (:documentation "Loads the user's config file, and the project's, whatever
is in them."))

(in-package :clide/extension/config)


;;; Code:
;;;
;;; The config is Lisp the user wrote, so it is read form by form in the
;;; clide-user package and each form is evaluated alone, under a handler:
;;; a form that fails is a problem and the next one still runs, and no
;;; failure leaves the file.  A form that cannot be read ends the file,
;;; as there is no telling where the next begins.  Methods:
;;;
;;;   config/problems    {path, exists, problems: [{message, line}]}
;;;       What loading the config found, with line the 1-based line a
;;;       form begins on.  path is null when there is no place to look.
;;;   config/reload      the same, after loading the config again, and
;;;       the project's file after it.  The forms a first load defined
;;;       stay defined, even if removed from the file; they go when clide
;;;       restarts.
;;;   config/project     {root}: the project is the folder root, a string,
;;;       or none when root is null.  Loads .vsclide.lisp from it, after
;;;       the user's config, so it can change what that set, and returns
;;;       what config/problems does.  The editor only says so for a
;;;       workspace the user trusts, as the file is code from whatever
;;;       was opened.
;;;
;;; Both config/problems and config/reload carry the project's own report
;;; as project, or null when there is no project.

(defclass problem ()
  ((message :initarg :message :reader problem-message)
   (line :initarg :line :reader problem-line))
  (:documentation "What went wrong with one form of the config."))

(defmethod print-object ((problem problem) stream)
  (print-unreadable-object (problem stream :type t)
    (format stream "line ~d: ~a" (problem-line problem)
            (problem-message problem))))

(defun make-problem (message line)
  "Return the problem MESSAGE, found in the form beginning on LINE."
  (make-instance 'problem :message message :line line))

(defstruct (config-state (:conc-name state-)
                         (:constructor make-config-state
                             (path exists problems)))
  "What loading the config found."
  path
  exists
  problems)

(defvar *state* (make-config-state nil nil '())
  "What the last load of the config found.")

(defvar *project-path* nil
  "The project's file, or NIL when no project has been named.")

(defvar *project-state* nil
  "What the last load of the project's file found, or NIL.")

(defvar *lock* (make-lock :name "clide-config")
  "Held while the config loads and while *STATE* and the project's
state change.")

(defun line-at (text position)
  "Return the 1-based line of TEXT that the index POSITION is on."
  (1+ (count #\Newline text :end (min position (length text)))))

(defun evaluate-form (form line)
  "Evaluate FORM, and return a problem for LINE if it signals an error,
or NIL.  Warnings and anything it prints stay out of the way."
  (handler-case
      (handler-bind ((warning #'muffle-warning))
        (eval form)
        nil)
    (error (condition)
      (make-problem (describe-condition condition) line))))

(defun load-forms (text)
  "Read and evaluate each form of TEXT in the clide-user package, and
return the problems found, in order."
  (let ((problems '())
        (*package* (find-package (user-package-name)))
        (*readtable* (copy-readtable nil))
        (*standard-output* *error-output*))
    (with-input-from-string (stream text)
      (loop
        (let ((start (progn (peek-char t stream nil nil)
                            (file-position stream))))
          (multiple-value-bind (form failure)
              (handler-case (values (read stream nil stream) nil)
                (error (condition) (values nil condition)))
            (cond (failure
                   (push (make-problem (describe-condition failure)
                                       (line-at text start))
                         problems)
                   (return))
                  ((eq form stream) (return))
                  (t (let ((problem (evaluate-form
                                     form (line-at text start))))
                       (when problem
                         (push problem problems)))))))))
    (nreverse problems)))

(defun load-config (path)
  "Load the config file PATH, and return what was found as a config
state.  A PATH of NIL or a file that is not there is no problem."
  (cond ((null path) (make-config-state nil nil '()))
        ((not (uiop:file-exists-p path))
         (make-config-state (namestring path) nil '()))
        (t (let ((text (handler-case (uiop:read-file-string path)
                         (error (condition)
                           (return-from load-config
                             (make-config-state
                              (namestring path) t
                              (list (make-problem
                                     (describe-condition condition)
                                     1))))))))
             (make-config-state (namestring path) t (load-forms text))))))

(defun reload-config (path)
  "Load the config file PATH again, keep what was found, and return it."
  (with-lock-held (*lock*)
    (setf *state* (load-config path))))

(defun project-file (root)
  "Return the path of the project file in the folder ROOT."
  (concatenate 'string (string-right-trim "/\\" root) "/.vsclide.lisp"))

(defun set-project (root)
  "Make the folder ROOT the project, or no project when ROOT is NIL, load
its .vsclide.lisp, and return what was found, or NIL with no project."
  (with-lock-held (*lock*)
    (setf *project-path* (and root (project-file root))
          *project-state* (and *project-path*
                               (load-config *project-path*)))))

(defun reload-project ()
  "Load the project's file again, keep what was found and return it, or
return NIL when there is no project."
  (with-lock-held (*lock*)
    (setf *project-state* (and *project-path*
                               (load-config *project-path*)))))

(defun state-object (state &optional (project *project-state*))
  "Return STATE as the result of the config methods, with the report on
PROJECT, a state or NIL, in it."
  (make-object
   "project" (if project (state-object project nil) 'null)
   "path" (state-path state)
   "exists" (and (state-exists state) t)
   "problems" (json-array
               (loop :for problem :in (state-problems state)
                     :collect (make-object
                               "message" (problem-message problem)
                               "line" (problem-line problem))))))

(defun register-config-methods (server path)
  "Register the config methods on SERVER, for the config file PATH."
  (register-method server "config/problems"
                   (lambda (params)
                     (declare (ignore params))
                     (with-lock-held (*lock*)
                       (state-object *state*))))
  (register-method server "config/reload"
                   (lambda (params)
                     (declare (ignore params))
                     (let ((state (reload-config path)))
                       (reload-project)
                       (state-object state))))
  (register-method server "config/project"
                   (lambda (params)
                     (let ((root (and (hash-table-p params)
                                      (gethash "root" params))))
                       (unless (or (null root) (eq root 'null)
                                   (stringp root))
                         (raise +invalid-params+
                                "root must be a string or null."))
                       (set-project (and (stringp root) root))
                       (with-lock-held (*lock*)
                         (state-object *state*)))))
  server)
