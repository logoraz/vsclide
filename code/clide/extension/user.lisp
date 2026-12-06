(defpackage :clide-user
  (:use :cl)
  (:import-from :clide/reader/forms
                #:define-forms)
  (:import-from :clide/extension/commands
                #:command
                #:run-command
                #:define-command)
  (:import-from :clide/extension/hooks
                #:event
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
                #:define-hook)
  (:import-from :clide/extension/indentation
                #:define-indentation)
  (:import-from :clide/templates/context
                #:context
                #:context-file
                #:context-root
                #:context-system
                #:context-package-name
                #:context-license
                #:context-author
                #:context-year
                #:file-context)
  (:import-from :clide/templates/template
                #:define-template
                #:expand-template
                #:unavailable)
  (:import-from :clide/extension/vscode
                #:vscode-error
                #:vscode-timeout
                #:show-message
                #:ask-input
                #:ask-choice
                #:ask-confirm
                #:editor-file
                #:editor-selection
                #:editor-text
                #:insert-text
                #:replace-selection
                #:replace-text)
  (:export #:define-forms
           #:command
           #:run-command
           #:define-command
           #:event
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
           #:define-hook
           #:define-indentation
           #:context
           #:context-file
           #:context-root
           #:context-system
           #:context-package-name
           #:context-license
           #:context-author
           #:context-year
           #:file-context
           #:define-template
           #:expand-template
           #:unavailable
           #:vscode-error
           #:vscode-timeout
           #:show-message
           #:ask-input
           #:ask-choice
           #:ask-confirm
           #:editor-file
           #:editor-selection
           #:editor-text
           #:insert-text
           #:replace-selection
           #:replace-text)
  (:documentation "The package the user's config.lisp is read in.  It
uses only what a config may call, so what it exports is the interface
the user has."))

(defpackage :clide/extension/user
  (:use :cl)
  (:export #:user-package-name
           #:describe-condition
           #:config-directory
           #:config-path)
  (:documentation "Where the user's config is, and the package it is
read in."))

(in-package :clide/extension/user)


;;; Code:
;;;
;;; The config is one file, config.lisp, in a directory named vsclide in
;;; the user's configuration directory, the same for every editor that
;;; runs the extension.  CLIDE_CONFIG, when set, names the file instead.

(defparameter *directory-name* "vsclide"
  "The name of the directory the config is in.")

(defparameter *file-name* "config.lisp"
  "The name of the config file.")

(defun describe-condition (condition)
  "Return the message of CONDITION as one line of text."
  (let ((text (handler-case (princ-to-string condition)
                (error () (type-of condition)))))
    (substitute #\Space #\Newline (string-trim '(#\Newline #\Space) text))))

(defun user-package-name ()
  "Return the name of the package the config is read in."
  "CLIDE-USER")

(defun environment-value (name getenv)
  "Return the value of the variable NAME by GETENV, or NIL when it is
unset or empty."
  (let ((value (funcall getenv name)))
    (and value (plusp (length value)) value)))

(defun config-directory (&key (getenv #'uiop:getenv)
                           (windows (uiop:os-windows-p)))
  "Return the directory the config is in, as a pathname, or NIL when
there is no place to look.  On Windows it is vsclide in APPDATA; else
vsclide in XDG_CONFIG_HOME, or in .config of the home directory.
GETENV and WINDOWS stand in for the environment, for testing."
  (let ((base (if windows
                  (environment-value "APPDATA" getenv)
                  (or (environment-value "XDG_CONFIG_HOME" getenv)
                      (let ((home (environment-value "HOME" getenv)))
                        (and home
                             (concatenate 'string
                                          (string-right-trim "/" home)
                                          "/.config")))))))
    (and base
         (uiop:ensure-directory-pathname
          (concatenate 'string
                       (string-right-trim "/\\" base)
                       "/" *directory-name*)))))

(defun config-path (&key (getenv #'uiop:getenv)
                      (windows (uiop:os-windows-p)))
  "Return the path of the config file, as a pathname, or NIL when there
is no place to look.  CLIDE_CONFIG names it when set; else it is
config.lisp in the config directory.  GETENV and WINDOWS stand in for
the environment, for testing."
  (let ((named (environment-value "CLIDE_CONFIG" getenv))
        (directory (config-directory :getenv getenv :windows windows)))
    (cond (named (pathname named))
          (directory (merge-pathnames *file-name* directory)))))
