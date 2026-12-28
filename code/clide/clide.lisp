(defpackage :clide
  (:use :cl)
  (:import-from :clide/parent
                #:wait-for-parent-exit)
  (:import-from :clide/base/server
                #:make-server
                #:register-method
                #:start-server)
  (:import-from :clide/ide
                #:register-ide-methods)
  (:import-from :clide/base/debugger
                #:register-debugger-methods)
  (:import-from :clide/base/inspector
                #:register-inspector-methods)
  (:import-from :clide/base/language
                #:register-language-methods)
  (:import-from :clide/base/compiler
                #:register-compiler-methods)
  (:import-from :clide/base/macrostep
                #:register-macrostep-methods)
  (:import-from :clide/base/system
                #:register-system-methods)
  (:import-from :clide/base/stickers
                #:register-sticker-methods)
  (:import-from :clide/base/indentation
                #:register-indentation-methods)
  (:import-from :clide/extension/indentation
                #:register-user-indentation-methods)
  (:import-from :clide/sexp/document
                #:register-document-methods)
  (:import-from :clide/extension/config
                #:register-config-methods)
  (:import-from :clide/extension/command-methods
                #:register-command-methods)
  (:import-from :clide/events
                #:register-event-methods)
  (:import-from :clide/extension/vscode
                #:install-requester)
  (:import-from :clide/startup
                #:start-config)
  (:export #:main)
  (:documentation "Entry point for the clide process."))

(in-package :clide)


;;; Code:

(defun register-builtin-methods (server &optional config-path)
  "Register the built-in methods on SERVER: ping, the ide/ methods and
the debugger, inspector, language, compiler, sticker and indentation
methods, the document methods, the config methods for CONFIG-PATH and
the command and event methods, and let the user's config ask VS Code
things."
  (register-method server "ping"
                   (lambda (params)
                     (declare (ignore params))
                     "pong"))
  (register-document-methods server)
  (register-config-methods server config-path)
  (let ((ide (register-ide-methods server)))
    (register-debugger-methods ide)
    (register-inspector-methods ide)
    (register-language-methods ide)
    (register-compiler-methods ide)
    (register-macrostep-methods ide)
    (register-system-methods ide)
    (register-sticker-methods ide)
    (register-indentation-methods ide)
    (register-user-indentation-methods ide)
    (register-command-methods ide)
    (register-event-methods ide))
  (install-requester server))

(defun log-to-stderr (control &rest args)
  "Write a formatted log line to standard error.
Standard output is reserved for the port announcement."
  (format *error-output* "clide: ~?~%" control args)
  (finish-output *error-output*))

(defun main ()
  "Read CLIDE_TOKEN, start the server on an ephemeral loopback port,
print one JSON line with the port to stdout, then block until the
extension that started it is gone."
  (let ((token (uiop:getenv "CLIDE_TOKEN")))
    (when (or (null token) (zerop (length token)))
      (format *error-output* "clide: CLIDE_TOKEN is not set.~%")
      (uiop:quit 2))
    (let ((server (make-server :token token :log-fn #'log-to-stderr))
          (config-path (start-config #'log-to-stderr)))
      (register-builtin-methods server config-path)
      (let ((port (start-server server)))
        (fresh-line)
        (format t "{\"port\":~d}~%" port)
        (finish-output)
        (wait-for-parent-exit)
        (log-to-stderr "parent is gone, exiting")
        (uiop:quit 0)))))
