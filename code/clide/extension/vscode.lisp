(defpackage :clide/extension/vscode
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:jsonrpc-error
                #:jsonrpc-error-code
                #:jsonrpc-error-message)
  (:import-from :clide/base/server
                #:request-client
                #:+client-timeout+)
  (:export #:install-requester
           #:vscode-error
           #:vscode-error-message
           #:vscode-timeout
           #:*requester*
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
  (:documentation "What the user's commands and hooks can ask of VS
Code: show a message, ask a question, read the active editor and change
it.  The functions are plain, as there is one editor to ask; how a call
reaches it is the business of the function in *REQUESTER*, which
INSTALL-REQUESTER connects to the server that talks to VS Code."))

(in-package :clide/extension/vscode)


;;; Code:

(define-condition vscode-error (error)
  ((message :initarg :message :reader vscode-error-message))
  (:report (lambda (condition stream)
             (write-string (vscode-error-message condition) stream)))
  (:documentation "VS Code could not do what was asked: no editor is
connected, none is open, or it answered with an error."))

(define-condition vscode-timeout (vscode-error) ()
  (:documentation "VS Code did not answer in time.  A question the user
did not answer is taken as cancelled, so only the calls that expect a
quick answer signal it."))

(defvar *requester* nil
  "A function of the method, the params and the seconds to wait that
asks VS Code and returns the result, a JSON value, or signals
VSCODE-ERROR.  NIL while nothing connects to VS Code.")

(defparameter *question-seconds* 300
  "How long a question waits for the user to answer.")

(defun ask (method params &key (timeout 30))
  "Ask VS Code to run METHOD with PARAMS, the pairs of a JSON object,
and return the result, with JSON null as NIL."
  (unless *requester*
    (error 'vscode-error :message "No editor is connected."))
  (let ((result (funcall *requester* method (apply #'make-object params)
                         timeout)))
    (if (eq result 'null) nil result)))

(defun ask-question (method params)
  "Ask VS Code a question for the user and return the answer; NIL when
the user cancels, or does not answer in time."
  (handler-case (ask method params :timeout *question-seconds*)
    (vscode-timeout () nil)))

(defun show-message (text &key (level :info))
  "Show TEXT to the user in VS Code.  LEVEL is :INFO, :WARNING or
:ERROR."
  (check-type text string)
  (ask "ui/message"
       (list "text" text
             "level" (ecase level
                       (:info "info")
                       (:warning "warning")
                       (:error "error"))))
  nil)

(defun ask-input (prompt &key default)
  "Ask the user for a line of text with PROMPT, starting from the
string DEFAULT if given.  Return the string, or NIL when the user
cancels."
  (check-type prompt string)
  (check-type default (or null string))
  (let ((answer (ask-question "ui/input"
                              (list "prompt" prompt
                                    "default" (or default 'null)))))
    (and (stringp answer) answer)))

(defun ask-choice (prompt items)
  "Ask the user to pick one of ITEMS, a list, shown as they print.
Return the item, or NIL when the user cancels."
  (check-type prompt string)
  (check-type items list)
  (let ((index (ask-question "ui/choice"
                             (list "prompt" prompt
                                   "items" (map 'vector #'princ-to-string
                                                items)))))
    (and (integerp index) (< -1 index (length items))
         (nth index items))))

(defun ask-confirm (text)
  "Ask the user to confirm TEXT.  Return true for yes, and NIL for no,
for a dismissed question, and for no answer in time."
  (check-type text string)
  (eq t (ask-question "ui/confirm" (list "text" text))))

(defun editor-field (field)
  "Return the FIELD, a string, of the active editor, or NIL when none
is open."
  (let ((value (ask "editor/state" (list "field" field))))
    (and (stringp value) value)))

(defun editor-file ()
  "Return the path of the file in the active editor, or NIL when none
is open or it is not a file."
  (editor-field "path"))

(defun editor-selection ()
  "Return the text selected in the active editor, \"\" when nothing is
selected, or NIL when no editor is open."
  (editor-field "selection"))

(defun editor-text ()
  "Return the whole text of the active editor, or NIL when none is
open."
  (editor-field "text"))

(defun edit (method text)
  "Ask VS Code to change the active editor with METHOD to TEXT."
  (check-type text string)
  (ask method (list "text" text))
  nil)

(defun insert-text (text)
  "Insert TEXT, a string, at the cursor of the active editor, as one
step that can be undone.  Signal VSCODE-ERROR when no editor is open."
  (edit "editor/insert" text))

(defun replace-selection (text)
  "Replace what is selected in the active editor with TEXT, a string,
as one step that can be undone.  Signal VSCODE-ERROR when no editor is
open."
  (edit "editor/replaceSelection" text))

(defun replace-text (text)
  "Replace the whole text of the active editor with TEXT, a string, as
one step that can be undone.  Signal VSCODE-ERROR when no editor is
open."
  (edit "editor/replaceAll" text))


;;; The server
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
