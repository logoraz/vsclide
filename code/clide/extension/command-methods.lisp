(defpackage :clide/extension/command-methods
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:raise
                #:+invalid-params+)
  (:import-from :clide/extension/commands
                #:command-name
                #:command-description
                #:find-command
                #:list-commands
                #:run-command)
  (:import-from :clide/base/server
                #:register-method)
  (:import-from :clide/base/hub
                #:hub-server
                #:find-optional-connection
                #:required-string
                #:json-array)
  (:import-from :clide/extension/user
                #:describe-condition)
  (:export #:+command-failed+
           #:register-command-methods)
  (:documentation "The command methods: list the commands the user's
config defines, and run one."))

(in-package :clide/extension/command-methods)


;;; Code:
;;;
;;; Requests:
;;;
;;;   commands/list   {}
;;;       -> {commands: [{name, description}]}, in the order of the names,
;;;          description null when the command has none.
;;;   commands/run    {name, connectionId?}
;;;       -> {message}, the string the command returned, or null.
;;;       Raises +command-failed+ when the command signals an error, and
;;;       +invalid-params+ when there is no command of that name.  With
;;;       no connection open the command runs with none.

(defconstant +command-failed+ -32004
  "A command signaled an error.")

(defun command-object (command)
  "Return COMMAND as an entry of the list."
  (make-object "name" (command-name command)
               "description" (or (command-description command) 'null)))

(defun run (command ide)
  "Run COMMAND for IDE and return the string it returned, or NIL.
Whatever it prints goes to standard error, as standard output carries
the announcement of the port."
  (let ((value (handler-case
                   (let ((*standard-output* *error-output*))
                     (run-command command ide))
                 (error (condition)
                   (raise +command-failed+
                          (format nil "~a: ~a" (command-name command)
                                  (describe-condition condition)))))))
    (and (stringp value) value)))

(defun register-command-methods (hub)
  "Register the command methods on the server of HUB."
  (let ((server (hub-server hub)))
    (register-method server "commands/list"
                     (lambda (params)
                       (declare (ignore params))
                       (make-object
                        "commands" (json-array
                                    (mapcar #'command-object
                                            (list-commands))))))
    (register-method server "commands/run"
                     (lambda (params)
                       (let* ((name (required-string params "name"))
                              (command (or (find-command name)
                                           (raise +invalid-params+
                                                  (format nil
                                                          "No command ~a."
                                                          name))))
                              (ide (find-optional-connection hub params)))
                         (make-object "message"
                                      (or (run command ide) 'null)))))
    server))
