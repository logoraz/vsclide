(defpackage :clide/base/extension
  (:use :cl)
  (:import-from :bordeaux-threads
                #:make-lock
                #:with-lock-held)
  (:import-from :clide/lib/jsonrpc
                #:make-object)
  (:import-from :clide/lib/extension
                #:user-package-name)
  (:import-from :clide/base/server
                #:register-method)
  (:import-from :clide/base/ide
                #:json-array)
  (:export #:load-config
           #:config-state
           #:state-path
           #:state-exists
           #:state-problems
           #:problem-message
           #:problem-line
           #:reload-config
           #:describe-condition
           #:register-config-methods)
  (:documentation "Loads the user's config file, whatever is in it."))

(in-package :clide/base/extension)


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
;;;   config/reload      the same, after loading the config again.  The
;;;       forms a first load defined stay defined, even if removed from
;;;       the file; they go when clide restarts.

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

(defvar *lock* (make-lock "clide-config")
  "Held while the config loads and while *STATE* changes.")

(defun line-at (text position)
  "Return the 1-based line of TEXT that the index POSITION is on."
  (1+ (count #\Newline text :end (min position (length text)))))

(defun describe-condition (condition)
  "Return the message of CONDITION as one line of text."
  (let ((text (handler-case (princ-to-string condition)
                (error () (type-of condition)))))
    (substitute #\Space #\Newline (string-trim '(#\Newline #\Space) text))))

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

(defun state-object (state)
  "Return STATE as the result of the config methods."
  (make-object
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
                     (state-object (reload-config path))))
  server)
