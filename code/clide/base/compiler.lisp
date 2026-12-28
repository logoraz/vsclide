(defpackage :clide/base/compiler
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:raise)
  (:import-from :clide/base/slynk-wire
                #:sym)
  (:import-from :clide/base/slynk-client
                #:slynk-error
                #:client-call-status)
  (:import-from :clide/base/hub
                #:ide
                #:require-client
                #:register-ide-method
                #:required-string
                #:required-integer
                #:optional-string
                #:optional-integer
                #:json-value
                #:json-array
                #:+slynk-failure+)
  (:import-from :clide/base/location
                #:location-object)
  (:export #:register-compiler-methods
           ;; For the stickers, which compile too
           #:result-object
           #:position-form
           #:policy-form
           #:*unsaved-buffer*)
  (:documentation "Compilation in a live image, for the ide methods."))

(in-package :clide/base/compiler)


;;; Code:
;;;
;;; Code that is compiled, unlike code that is evaluated, remembers
;;; where it came from: the debugger can open the source of a frame and
;;; the image can find the definition.  The compiler also reports what
;;; it thinks of the code.  Requests:
;;;
;;;   ide/compile {code, position, file?, package?, debug?}
;;;       compile and load the string CODE, which starts at the
;;;       character offset POSITION (from 0) of FILE, or of a buffer
;;;       with no file when FILE is absent
;;;   ide/compileFile {file, load?, debug?}
;;;       compile FILE, and load the fasl when LOAD is true and the
;;;       compiler succeeded; slynk leaves the loading to the client
;;;
;;; With debug, an integer from 0 to 3, the code is compiled with that
;;; debug quality, which keeps more for the debugger to show.
;;;
;;; Both reply with
;;;
;;;   {ok, aborted, seconds, fasl, notes: [note]}
;;;
;;; where ok is the compiler's success, aborted is true when the user
;;; left a debugger that the loaded code entered, and a note is
;;;
;;;   {severity, message, context, location}
;;;
;;; with severity one of error, read-error, warning, style-warning,
;;; redefinition, note and the deprecation warnings, and location as in
;;; location.lisp; its file is null for code compiled from a buffer,
;;; which is the file asked about.  An error while loading enters the
;;; debugger, as with ide/eval, and the reply comes when it is left.

(defparameter *unsaved-buffer* "untitled"
  "The name of the buffer that code with no file is compiled from.")

(defun note-object (note)
  "Return the JSON object for NOTE, the plist of one compiler note."
  (make-object "severity" (json-value (getf note :severity))
               "message" (json-value (getf note :message))
               "context" (json-value (getf note :source-context))
               "location" (location-object (getf note :location))))

(defun result-object (result aborted)
  "Return the JSON object for RESULT, slynk's
(:COMPILATION-RESULT NOTES SUCCESSP DURATION LOADP FASLFILE), or for an
aborted compilation when ABORTED is true."
  (if aborted
      (make-object "ok" nil "aborted" t "seconds" 0 "fasl" 'null
                   "notes" (json-array nil))
      (destructuring-bind (kind notes successp duration &optional loadp fasl)
          result
        (declare (ignore kind loadp))
        (make-object "ok" (and successp t)
                     "aborted" nil
                     "seconds" (json-value duration)
                     "fasl" (json-value fasl)
                     "notes" (json-array (mapcar #'note-object notes))))))

(defun run-compilation (ide form package)
  "Evaluate the wire FORM, a call that compiles, and return the JSON
object for what it did."
  (let ((client (require-client ide)))
    (handler-case
        (multiple-value-bind (status value)
            (client-call-status client form :package package :timeout nil)
          (case status
            (:ok (result-object value nil))
            (:abort (result-object nil t))
            (t (raise +slynk-failure+ (format nil "~a" value)))))
      (slynk-error (condition)
        (raise +slynk-failure+ (princ-to-string condition))))))

(defun position-form (position)
  "Return the wire form for the offset POSITION, counted from 0, as
slynk wants it, from 1."
  (list (sym "quote") (list (list :position (1+ position)))))

(defun policy-form (debug)
  "Return the wire form of the compiler policy that asks for the debug
quality DEBUG, from 0 to 3, as SLY's C-u does, or NIL when DEBUG is not
an integer: the image's own policy."
  (when (integerp debug)
    (list (sym "cl:list")
          (list (sym "cl:cons")
                (list (sym "quote") (sym "cl:debug"))
                (max 0 (min 3 debug))))))

(defun compile-string-form (code position file &optional debug)
  "Return the wire form that compiles CODE, which starts at the offset
POSITION, counted from 0, of FILE, with the debug quality DEBUG if that
is an integer.  Slynk counts positions from 1."
  (list (sym "slynk:compile-string-for-emacs")
        code
        (or file *unsaved-buffer*)
        (position-form position)
        file
        (policy-form debug)))

(defun compile-string (ide params)
  "Handle ide/compile: compile and load a string of code."
  (run-compilation ide
                   (compile-string-form (required-string params "code")
                                        (required-integer params "position")
                                        (optional-string params "file")
                                        (optional-integer params "debug"))
                   (optional-string params "package")))

(defun compile-file-call (file load &optional debug)
  "Return the wire form that compiles FILE, and loads it when LOAD, with
the debug quality DEBUG if that is an integer."
  (append (list (sym "slynk:compile-file-for-emacs") file (and load t))
          (when (integerp debug)
            (list :policy (policy-form debug)))))

(defun load-fasl (ide result)
  "Load the fasl RESULT names, as slynk leaves to the client, and return
RESULT.  An error while loading enters the debugger, as with ide/eval;
leaving it by an abort makes RESULT aborted."
  (let ((client (require-client ide)))
    (handler-case
        (multiple-value-bind (status value)
            (client-call-status client
                                (list (sym "slynk:load-file")
                                      (gethash "fasl" result))
                                :timeout nil)
          (case status
            (:ok nil)
            (:abort (setf (gethash "ok" result) nil
                          (gethash "aborted" result) t))
            (t (raise +slynk-failure+ (format nil "~a" value)))))
      (slynk-error (condition)
        (raise +slynk-failure+ (princ-to-string condition))))
    result))

(defun compile-source-file (ide params)
  "Handle ide/compileFile: compile a file, perhaps loading it.  Slynk
only compiles; the load is ours, and is skipped when compiling failed."
  (let ((load (eq (gethash "load" params) t))
        (result (run-compilation
                 ide
                 (compile-file-call (required-string params "file") nil
                                    (optional-integer params "debug"))
                 nil)))
    (if (and load
             (eq t (gethash "ok" result))
             (stringp (gethash "fasl" result)))
        (load-fasl ide result)
        result)))


;;; Registration

(defun register-compiler-methods (hub)
  "Register the compiler methods on HUB, a value of
REGISTER-IDE-METHODS."
  (loop :for (name function)
          :in `(("ide/compile" ,#'compile-string)
                ("ide/compileFile" ,#'compile-source-file))
        :do (register-ide-method hub name function))
  hub)
