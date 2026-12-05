(defpackage :clide/base/vscode
  (:use :cl)
  (:import-from :clide/lib/jsonrpc
                #:jsonrpc-error
                #:jsonrpc-error-code
                #:jsonrpc-error-message)
  (:import-from :clide/base/server
                #:request-client
                #:+client-timeout+)
  (:import-from :clide/lib/vscode
                #:*requester*
                #:vscode-error
                #:vscode-timeout)
  (:export #:install-requester)
  (:documentation "Connects the functions the user's config calls to
ask VS Code something to the server that talks to it."))

(in-package :clide/base/vscode)


;;; Code:
;;;
;;; Requests clide makes of the editor, which jekyl answers:
;;;
;;;   ui/message          {text, level}                -> null
;;;   ui/input            {prompt, default}            -> string | null
;;;   ui/choice           {prompt, items}              -> index | null
;;;   ui/confirm          {text}                       -> boolean
;;;   editor/state        {field}                      -> string | null
;;;       field is "path", "selection" or "text"; null when no editor
;;;       is open.
;;;   editor/insert           {text}                   -> null
;;;   editor/replaceSelection {text}                   -> null
;;;   editor/replaceAll       {text}                   -> null
;;;       The edits are one step that can be undone, and fail when no
;;;       editor is open.

(defun install-requester (server)
  "Make the functions of the user's config that ask VS Code ask the
client of SERVER, and return SERVER.  A failure of the call, or the
error the editor answers with, is signalled as a VSCODE-ERROR, and a
call that is not answered in time as a VSCODE-TIMEOUT."
  (setf *requester*
        (lambda (method params timeout)
          (handler-case (request-client server method params
                                        :timeout timeout)
            (jsonrpc-error (condition)
              (error (if (eql (jsonrpc-error-code condition)
                              +client-timeout+)
                         'vscode-timeout
                         'vscode-error)
                     :message (jsonrpc-error-message condition))))))
  server)
