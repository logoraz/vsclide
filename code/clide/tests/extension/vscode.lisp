(defpackage :clide/tests/extension/vscode
  (:use :cl :5am)
  (:import-from :bordeaux-threads-2
                #:join-thread)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :clide/base/jsonrpc
                #:read-message
                #:write-message
                #:make-response
                #:make-error-response)
  (:import-from :clide/extension/vscode
                #:*requester*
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
                #:replace-text
                #:install-requester)
  (:import-from :clide/tests/harness/server
                #:call
                #:in-thread
                #:with-test-client)
  (:documentation "Calls from the user config into VS Code."))

(in-package :clide/tests/extension/vscode)


;;; Code:

(in-suite extension-suite)

;;; Calls into VS Code

(defvar *asked* '()
  "The calls the stub of the tests has been given, last first, each a
list of the method, its params as an alist and the seconds to wait.")

(defmacro with-editor ((result) &body body)
  "Run BODY with every call to VS Code recorded in *ASKED* and answered
with RESULT, a form evaluated for each call."
  `(let ((*asked* '())
         (*requester*
           (lambda (method params seconds)
             (push (list method
                         (loop :for key :being :the :hash-keys :of params
                                 :using (hash-value value)
                               :collect (cons key value))
                         seconds)
                   *asked*)
             ,result)))
     ,@body))

(defun asked-params (method)
  "Return the params of the last call to METHOD, as an alist."
  (second (find method *asked* :key #'first :test #'string=)))

(test the-messages-and-edits-name-their-calls
  "Each function asks for its method, with the text it was given."
  (with-editor ('null)
    (show-message "hi" :level :error)
    (insert-text "a")
    (replace-selection "b")
    (replace-text "c")
    (is (equal '("ui/message" "editor/insert" "editor/replaceSelection"
                 "editor/replaceAll")
               (reverse (mapcar #'first *asked*))))
    (is (equal "error" (cdr (assoc "level" (asked-params "ui/message")
                                   :test #'string=))))
    (is (equal "b" (cdr (assoc "text"
                               (asked-params "editor/replaceSelection")
                               :test #'string=))))))

(test a-question-answers-with-nil-when-cancelled
  "NIL for a cancelled input or choice, and for a no or no answer."
  (with-editor ('null)
    (is (null (ask-input "Name?" :default "x")))
    (is (null (ask-choice "Pick" '(:a :b))))
    (is (null (ask-confirm "Sure?")))
    (is (equal "x" (cdr (assoc "default" (asked-params "ui/input")
                               :test #'string=))))))

(test a-choice-returns-the-item-not-its-text
  "The items go as the text they print, and the index comes back as the
item."
  (with-editor (1)
    (is (eq :b (ask-choice "Pick" '(:a :b :c))))
    (is (equalp #("A" "B" "C")
                (cdr (assoc "items" (asked-params "ui/choice")
                            :test #'string=)))))
  (with-editor (7)
    (is (null (ask-choice "Pick" '(:a :b))))))

(test a-question-waits-long-and-a-message-does-not
  "A question waits for the user for minutes, a message for seconds."
  (with-editor ("x")
    (ask-input "Name?")
    (show-message "hi")
    (is (< 60 (third (find "ui/input" *asked* :key #'first
                                              :test #'string=))))
    (is (> 60 (third (find "ui/message" *asked* :key #'first
                                                :test #'string=))))))

(test ask-confirm-is-true-only-for-yes
  "True is yes; false and anything else is not."
  (with-editor (t) (is (eq t (ask-confirm "Sure?"))))
  (with-editor (nil) (is (null (ask-confirm "Sure?")))))

(test the-editor-fields-are-strings-or-nil
  "Reading the editor gives a string, or NIL when no editor is open."
  (with-editor ("text")
    (is (equal "text" (editor-file)))
    (is (equal "text" (editor-selection)))
    (is (equal "text" (editor-text)))
    (is (equal '("path" "selection" "text")
               (reverse (mapcar (lambda (call)
                                  (cdr (assoc "field" (second call)
                                              :test #'string=)))
                                *asked*)))))
  (with-editor ('null)
    (is (null (editor-file)))
    (is (null (editor-text)))))

(test a-timeout-cancels-a-question-and-fails-a-message
  "A question not answered in time is cancelled; a message that cannot
be delivered signals."
  (let ((*requester* (lambda (method params seconds)
                       (declare (ignore method params seconds))
                       (error 'vscode-timeout :message "late"))))
    (is (null (ask-input "Name?")))
    (signals vscode-timeout (show-message "hi"))))

(test without-an-editor-the-functions-signal
  "With nothing connected, and for what is not a string, an error."
  (let ((*requester* nil))
    (signals vscode-error (show-message "hi"))
    (signals vscode-error (editor-text)))
  (with-editor ('null)
    (signals type-error (insert-text 42))
    (signals type-error (ask-input 7))))

(test the-functions-of-the-config-reach-the-client
  "show-message sends ui/message; ask-input is NIL when the user cancels
and when no answer comes; an error of the editor is a VSCODE-ERROR."
  (with-test-client (server stream)
    (install-requester server)
    (let ((thread (in-thread (lambda () (show-message "hi" :level :warning)))))
      (let ((message (read-message stream))
            (params nil))
        (setf params (gethash "params" message))
        (is (equal "ui/message" (gethash "method" message)))
        (is (equal "hi" (gethash "text" params)))
        (is (equal "warning" (gethash "level" params)))
        (write-message stream (make-response (gethash "id" message) nil)))
      (is (eq :ok (first (join-thread thread)))))
    (let ((thread (in-thread (lambda () (ask-input "Name?")))))
      (let ((message (read-message stream)))
        (write-message stream (make-response (gethash "id" message) nil)))
      (is (equal '(:ok nil) (join-thread thread))))
    (let ((thread (in-thread (lambda () (show-message "x")))))
      (let ((message (read-message stream)))
        (write-message stream (make-error-response (gethash "id" message)
                                                   -32010 "No editor.")))
      (let ((outcome (join-thread thread)))
        (is (eq :error (first outcome)))
        (is (typep (second outcome) 'vscode-error))
        (is (not (typep (second outcome) 'vscode-timeout)))))))
