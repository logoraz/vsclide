(defpackage :clide/tests/base
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:suite)
  (:import-from :usocket
                #:socket-connect
                #:socket-close
                #:socket-stream)
  (:import-from :clide/lib/jsonrpc
                #:read-message
                #:write-message
                #:make-object
                #:make-response
                #:make-error-response
                #:jsonrpc-error
                #:jsonrpc-error-code
                #:jsonrpc-error-message)
  (:import-from :clide/base/server
                #:make-server
                #:server-port
                #:register-method
                #:broadcast
                #:request-client
                #:+client-unavailable+
                #:+client-timeout+
                #:start-server
                #:stop-server)
  (:import-from :clide/base/document
                #:document-symbols)
  (:import-from :clide/base/extension
                #:load-config
                #:state-path
                #:state-exists
                #:state-problems
                #:set-project
                #:reload-project
                #:project-file
                #:problem-message
                #:problem-line
                #:register-config-methods)
  (:import-from :clide/lib/commands
                #:find-command)
  (:import-from :clide/lib/forms
                #:find-form
                #:form-role)
  (:import-from :bordeaux-threads
                #:make-thread
                #:join-thread)
  (:import-from :clide/base/vscode
                #:install-requester)
  (:import-from :clide/lib/vscode
                #:show-message
                #:ask-input
                #:vscode-error
                #:vscode-timeout)
  (:import-from :clide/lib/hooks
                #:event)
  (:import-from :clide/base/hooks
                #:fire-hook)
  (:import-from :clide/base/ide
                #:register-ide-methods)
  (:import-from :clide/base/events
                #:register-event-methods)
  (:import-from :clide/base/indentation
                #:register-indentation-methods)
  (:import-from :clide/base/commands
                #:+command-failed+
                #:register-command-methods)
  (:export #:base-suite)
  (:documentation "Tests for the base module."))

(in-package :clide/tests/base)


;;; Code:

(def-suite base-suite
  :description "Tests for base module."
  :in suite)

(in-suite base-suite)

(defun token ()
  "Return the session token used by the test server."
  "locutus-token")

(defun make-test-server ()
  "Return a started server with ping and a slow method registered, and
its port as the second value."
  (let ((server (make-server :token (token))))
    (register-method server "ping" (lambda (params)
                                     (declare (ignore params))
                                     "pong"))
    (register-method server "slow" (lambda (params)
                                     (declare (ignore params))
                                     (sleep 1)
                                     "slow-done"))
    (register-method server "emit"
                     (lambda (params)
                       (declare (ignore params))
                       (broadcast server "event" (make-object "n" 1))
                       "emitted"))
    (values server (start-server server))))

(defmacro with-test-server ((port) &body body)
  "Run BODY with PORT bound to a running test server, then stop it."
  (let ((server (gensym "SERVER")))
    `(multiple-value-bind (,server ,port) (make-test-server)
       (unwind-protect (progn ,@body)
         (stop-server ,server)))))

(defun connect (port)
  "Open a binary client connection to PORT.  Return the socket and its
stream."
  (let ((socket (socket-connect "127.0.0.1" port
                                :element-type '(unsigned-byte 8))))
    (values socket (socket-stream socket))))

(defun request (id method &optional params)
  "Return a request object for ID, METHOD and optional PARAMS."
  (let ((message (make-object "jsonrpc" "2.0" "id" id "method" method)))
    (when params
      (setf (gethash "params" message) params))
    message))

(defun call (stream id method &optional params)
  "Send a request on STREAM and return the reply."
  (write-message stream (request id method params))
  (read-message stream))

(defun initialize (stream token)
  "Send initialize with TOKEN on STREAM and return the reply."
  (call stream 1 "initialize" (make-object "token" token)))

(defun error-code (reply)
  "Return the error code in REPLY, or NIL when it is not an error."
  (let ((error-object (gethash "error" reply)))
    (and error-object (gethash "code" error-object))))

(test ping-round-trip
  "initialize with the token, then ping returns pong."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (is (null (error-code (initialize stream (token)))))
             (is (string= "pong" (gethash "result"
                                          (call stream 2 "ping")))))
        (socket-close socket)))))

(test wrong-token-rejected
  "A wrong token gets +UNAUTHORIZED+ and the connection closes."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (is (= -32001 (error-code (initialize stream "wrong"))))
             (is (eq :eof (read-message stream))))
        (socket-close socket)))))

(test first-message-must-initialize
  "Any other first method is rejected."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (is (= -32001 (error-code (call stream 1 "ping"))))
             (is (eq :eof (read-message stream))))
        (socket-close socket)))))

(test unknown-method
  "An unknown method returns +METHOD-NOT-FOUND+."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (initialize stream (token))
             (is (= -32601 (error-code (call stream 2 "nope")))))
        (socket-close socket)))))

(test concurrent-clients
  "Two clients are served at the same time."
  (with-test-server (port)
    (multiple-value-bind (socket-a stream-a) (connect port)
      (multiple-value-bind (socket-b stream-b) (connect port)
        (unwind-protect
             (progn
               (initialize stream-a (token))
               (initialize stream-b (token))
               (write-message stream-a (request 2 "slow"))
               (let* ((start (get-internal-real-time))
                      (reply (call stream-b 2 "ping"))
                      (elapsed (/ (- (get-internal-real-time) start)
                                  internal-time-units-per-second)))
                 (is (string= "pong" (gethash "result" reply)))
                 (is (< elapsed 0.5)))
               (is (string= "slow-done"
                            (gethash "result" (read-message stream-a)))))
          (socket-close socket-a)
          (socket-close socket-b))))))

(test requests-overlap-on-one-connection
  "A fast request is answered while a slow one on the same connection
is still running."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (initialize stream (token))
             (write-message stream (request 2 "slow"))
             (write-message stream (request 3 "ping"))
             (let ((first (read-message stream))
                   (second (read-message stream)))
               (is (= 3 (gethash "id" first)))
               (is (string= "pong" (gethash "result" first)))
               (is (= 2 (gethash "id" second)))
               (is (string= "slow-done" (gethash "result" second)))))
        (socket-close socket)))))

(test broadcast-reaches-ready-clients
  "A notification comes before the reply of the method that sent it,
and has no id."
  (with-test-server (port)
    (multiple-value-bind (socket stream) (connect port)
      (unwind-protect
           (progn
             (initialize stream (token))
             (write-message stream (request 2 "emit"))
             (let ((notification (read-message stream))
                   (reply (read-message stream)))
               (is (string= "event" (gethash "method" notification)))
               (is (null (gethash "id" notification)))
               (is (= 1 (gethash "n" (gethash "params" notification))))
               (is (string= "emitted" (gethash "result" reply)))))
        (socket-close socket)))))


;;; Document symbols

(defun symbol-names (text &rest keys)
  "Return the names of the symbols of TEXT, as DOCUMENT-SYMBOLS finds them."
  (mapcar #'first (apply #'document-symbols text keys)))

(test document-symbols-leave-out-strings-and-comments
  "Words of strings, comments and numbers are no symbols."
  (is (equal '("defun" "greet" "name" "format")
             (symbol-names
              (format nil "; talks about locutus~%~
                           (defun greet (name) \"hello locutus\" ~
                           (format t 12 name))")))))

(test document-symbols-kinds-and-counts
  "A definition gives its name a kind; uses are counted."
  (let ((symbols (document-symbols
                  "(defun foo (xs) (foo xs :key)) (defclass point ())")))
    (is (equal '("foo" "function" 2) (assoc "foo" symbols :test #'string=)))
    (is (equal "class" (second (assoc "point" symbols :test #'string=))))
    (is (equal "keyword" (second (assoc ":key" symbols :test #'string=))))
    (is (equal "symbol" (second (assoc "xs" symbols :test #'string=))))))

(test document-symbols-struct-name-in-a-list
  "A defstruct named as a list defines the first symbol of that list."
  (let ((symbols (document-symbols "(defstruct (point (:include base)) x1)")))
    (is (equal "class" (second (assoc "point" symbols :test #'string=))))
    (is (equal 1 (third (assoc "point" symbols :test #'string=))))))

(test document-symbols-follow-features
  "The branch a feature expression rejects adds no symbols, and the
expression itself is no symbol."
  (is (equal '("yes-form")
             (symbol-names "#+sbcl yes-form #-sbcl no-form"
                           :features '(:sbcl))))
  (is (equal '("no-form")
             (symbol-names "#+sbcl yes-form #-sbcl no-form"
                           :features '(:ccl)))))

(test document-symbols-incomplete-text
  "Text cut off mid-form still gives its symbols."
  (is (equal '("defun" "foo" "bar" "baz")
             (symbol-names "(defun foo (bar) (baz"))))

(test document-symbols-spelling
  "A symbol keeps its first spelling, and #: is not part of it."
  (is (equal '("Foo" "bar")
             (symbol-names "(Foo FOO foo #:bar)"))))


;;; Config

(defun config-problems (text)
  "Load TEXT as a config file and return its problems, each as a list
of its line and message.  What the compiler says of it is thrown away,
and its summary is made here, not at the end of the test run."
  (uiop:with-temporary-file (:stream out :pathname path
                             :direction :output :type "lisp")
    (write-string text out)
    (finish-output out)
    (let ((state (let ((*error-output* (make-broadcast-stream)))
                   (with-compilation-unit (:override t)
                     (load-config path)))))
      (mapcar (lambda (problem)
                (list (problem-line problem) (problem-message problem)))
              (state-problems state)))))

(test config-defines-forms
  "A config calls define-forms, and the form is known afterward."
  (is (null (config-problems
             "(define-forms :definer '(\"defroute-locutus\")
                           :kind :function :shape :lambda-list)")))
  (is (eq :definer (form-role (find-form "defroute-locutus")))))

(test config-continues-after-a-bad-form
  "A form that fails is a problem on its line and the rest still run."
  (let ((problems
          (config-problems
           (format nil "(error \"boom\")~%~
                        (define-forms :definer '(\"defnext-locutus\"))~%~
                        (no-such-function-locutus)"))))
    (is (equal '(1 3) (mapcar #'first problems)))
    (is (search "boom" (second (first problems))))
    (is (eq :definer (form-role (find-form "defnext-locutus"))))))

(test config-stops-at-an-unreadable-form
  "A form that cannot be read ends the file, and the ones before it ran."
  (let ((problems
          (config-problems
           (format nil "(define-forms :definer '(\"defbefore-locutus\"))~%~
                        (unclosed"))))
    (is (equal '(2) (mapcar #'first problems)))
    (is (eq :definer (form-role (find-form "defbefore-locutus"))))))

(test config-missing-file-is-fine
  "No file, and no path, are no problem."
  (let ((state (load-config "/nonexistent/locutus/config.lisp")))
    (is (not (state-exists state)))
    (is (null (state-problems state))))
  (is (null (state-path (load-config nil)))))

(test config-methods-report-problems
  "config/reload loads the file again, and config/problems says what
it found."
  (uiop:with-temporary-file (:stream out :pathname path
                             :direction :output :type "lisp")
    (write-string (format nil "(+ 1 2)~%(error \"boom\")") out)
    (finish-output out)
    (let ((server (make-server :token (token))))
      (register-config-methods server path)
      (let ((port (start-server server)))
        (unwind-protect
             (multiple-value-bind (socket stream) (connect port)
               (unwind-protect
                    (progn
                      (initialize stream (token))
                      (let* ((reply (call stream 2 "config/reload"))
                             (result (gethash "result" reply))
                             (problems (gethash "problems" result)))
                        (is (gethash "exists" result))
                        (is (= 1 (length problems)))
                        (is (= 2 (gethash "line" (aref problems 0)))))
                      (let ((result (gethash "result"
                                             (call stream 3
                                                   "config/problems"))))
                        (is (= 1 (length (gethash "problems" result))))))
                 (socket-close socket)))
          (stop-server server))))))


;;; Project config

(defmacro with-project ((root) text &body body)
  "Run BODY with ROOT a folder holding .vsclide.lisp with TEXT, or no
file when TEXT is NIL.  What the compiler says is thrown away."
  `(let* ((,root (namestring
                  (uiop:ensure-directory-pathname
                   (merge-pathnames
                    (format nil "locutus-project-~36r/" (random (expt 36 8)))
                    (uiop:temporary-directory)))))
          (*error-output* (make-broadcast-stream)))
     (ensure-directories-exist ,root)
     (unwind-protect
          (progn
            (when ,text
              (with-open-file (out (project-file ,root) :direction :output)
                (write-string ,text out)))
            ,@body)
       (set-project nil)
       (uiop:delete-directory-tree (pathname ,root) :validate t))))

(test the-project-file-is-loaded-and-reported
  "The project's file is read in the package of the config, a form that
fails is a problem on its line, and the next one still runs."
  (with-project (root)
      (format nil "(define-command locutus-project ()~%  \"p\")~%~
                   (error \"boom\")~%~
                   (define-command locutus-later () \"l\")")
    (let ((state (set-project root)))
      (is (equal (project-file root) (state-path state)))
      (is (state-exists state))
      (is (equal '(3) (mapcar #'problem-line (state-problems state))))
      (is (find-command "locutus-project"))
      (is (find-command "locutus-later")))))

(test a-project-without-a-file-is-fine
  "A folder with no .vsclide.lisp has no problem, and no project is NIL."
  (with-project (root) nil
    (let ((state (set-project root)))
      (is (not (state-exists state)))
      (is (null (state-problems state)))))
  (is (null (set-project nil))))

(test reload-project-loads-the-file-again
  "A reload reads what the file says now."
  (with-project (root) "(error \"first\")"
    (set-project root)
    (with-open-file (out (project-file root) :direction :output
                                             :if-exists :supersede)
      (write-string "(+ 1 2)" out))
    (is (null (state-problems (reload-project)))))
  (is (null (reload-project))))

(test config-methods-carry-the-project
  "config/project loads the file and says what it found; config/problems
and config/reload carry it as project, null with none."
  (with-project (root) (format nil "(+ 1 2)~%(error \"boom\")")
    (let ((server (make-server :token (token))))
      (register-config-methods server nil)
      (let ((port (start-server server)))
        (unwind-protect
             (multiple-value-bind (socket stream) (connect port)
               (unwind-protect
                    (progn
                      (initialize stream (token))
                      (is (eq 'null
                              (gethash "project"
                                       (gethash "result"
                                                (call stream 2
                                                      "config/problems")))))
                      (let* ((result (gethash
                                      "result"
                                      (call stream 3 "config/project"
                                            (make-object "root" root))))
                             (project (gethash "project" result)))
                        (is (equal (project-file root)
                                   (gethash "path" project)))
                        (is (= 1 (length (gethash "problems" project))))
                        (is (= 2 (gethash "line"
                                          (aref (gethash "problems" project)
                                                0)))))
                      (is (= 1 (length
                                (gethash
                                 "problems"
                                 (gethash "project"
                                          (gethash "result"
                                                   (call stream 4
                                                         "config/reload")))))))
                      (is (eq 'null
                              (gethash "project"
                                       (gethash "result"
                                                (call stream 5
                                                      "config/project"
                                                      (make-object
                                                       "root" 'null))))))
                      (is (eql -32602
                               (error-code
                                (call stream 6 "config/project"
                                      (make-object "root" 7))))))
                 (socket-close socket)))
          (stop-server server))))))


;;; Commands

(defun define-in-user (text)
  "Evaluate the form in TEXT in the package of the user's config."
  (let ((*package* (find-package :clide-user)))
    (eval (read-from-string text))))

(test command-methods-list-and-run
  "commands/list names the commands, and commands/run runs one and
returns the string it gave."
  (define-in-user "(define-command locutus-hello () \"Say hello.\"
                     \"hello\")")
  (define-in-user "(define-command locutus-silent () 42)")
  (define-in-user "(define-command locutus-broken ()
                     (print \"noise\")
                     (error \"boom\"))")
  (let* ((server (make-server :token (token)))
         (hub (register-ide-methods server)))
    (register-command-methods hub)
    (let ((port (start-server server)))
      (unwind-protect
           (multiple-value-bind (socket stream) (connect port)
             (unwind-protect
                  (flet ((run-it (id name)
                           (call stream id "commands/run"
                                 (make-object "name" name))))
                    (initialize stream (token))
                    (let* ((reply (call stream 2 "commands/list"))
                           (commands (gethash
                                      "commands"
                                      (gethash "result" reply)))
                           (hello (find "locutus-hello" commands
                                        :key (lambda (entry)
                                               (gethash "name" entry))
                                        :test #'string=)))
                      (is (equal "Say hello."
                                 (gethash "description" hello))))
                    (is (equal "hello"
                               (gethash "message"
                                        (gethash "result"
                                                 (run-it 3 "locutus-hello")))))
                    (is (not (stringp
                              (gethash "message"
                                       (gethash "result"
                                                (run-it 4 "locutus-silent"))))))
                    (let ((reply (run-it 5 "locutus-broken")))
                      (is (eql +command-failed+ (error-code reply)))
                      (is (search "locutus-broken: boom"
                                  (gethash "message"
                                           (gethash "error" reply)))))
                    (is (eql -32602 (error-code (run-it 6 "locutus-missing")))))
               (socket-close socket)))
        (stop-server server)))))


;;; Calls to the client

(defun in-thread (function)
  "Run FUNCTION in a thread and return the thread, which returns
(:OK VALUE) or, when FUNCTION signals an error, (:ERROR CONDITION)."
  (make-thread (lambda ()
                 (handler-case (list :ok (funcall function))
                   (error (condition) (list :error condition))))))

(defmacro with-test-client ((server stream) &body body)
  "Run BODY with SERVER, started, with ping, and with a client that has
completed the handshake on STREAM, a binary stream."
  (let ((port (gensym "PORT")) (socket (gensym "SOCKET")))
    `(let* ((,server (let ((made (make-server :token (token))))
                       (register-method made "ping"
                                        (lambda (params)
                                          (declare (ignore params))
                                          "pong"))
                       made))
            (,port (start-server ,server)))
       (unwind-protect
            (multiple-value-bind (,socket ,stream) (connect ,port)
              (unwind-protect
                   (progn (initialize ,stream (token))
                          (sleep 0.2)
                          ,@body)
                (socket-close ,socket)))
         (stop-server ,server)))))

(test request-client-asks-the-client-and-returns-its-result
  "The client gets a request with an id, and the result it answers with
is what the call returns."
  (with-test-client (server stream)
    (let ((thread (in-thread
                   (lambda ()
                     (request-client server "ui/message"
                                     (make-object "text" "hello"))))))
      (let ((message (read-message stream)))
        (is (equal "ui/message" (gethash "method" message)))
        (is (equal "hello" (gethash "text" (gethash "params" message))))
        (write-message stream (make-response (gethash "id" message)
                                             (make-object "done" t))))
      (let ((outcome (join-thread thread)))
        (is (eq :ok (first outcome)))
        (is (eq t (gethash "done" (second outcome))))))))

(test request-client-raises-what-the-client-answers-with-an-error
  "An error reply is raised with its code and message."
  (with-test-client (server stream)
    (let ((thread (in-thread
                   (lambda () (request-client server "editor/insert"
                                              (make-object "text" "x"))))))
      (let ((message (read-message stream)))
        (write-message stream (make-error-response (gethash "id" message)
                                                   -32010 "No editor.")))
      (let ((outcome (join-thread thread)))
        (is (eq :error (first outcome)))
        (is (eql -32010 (jsonrpc-error-code (second outcome))))
        (is (equal "No editor." (jsonrpc-error-message (second outcome))))))))

(test request-client-times-out-and-drops-the-late-reply
  "A client that does not answer in time raises +CLIENT-TIMEOUT+; its
reply, when it comes, harms nothing."
  (with-test-client (server stream)
    (let ((thread (in-thread
                   (lambda () (request-client server "ui/input" nil
                                              :timeout 0.3)))))
      (let ((message (read-message stream)))
        (let ((outcome (join-thread thread)))
          (is (eq :error (first outcome)))
          (is (eql +client-timeout+ (jsonrpc-error-code (second outcome)))))
        (write-message stream (make-response (gethash "id" message) "late")))
      (is (equal "pong"
                 (progn (write-message stream
                                       (make-object "jsonrpc" "2.0" "id" 9
                                                    "method" "ping"))
                        (gethash "result" (read-message stream))))))))

(test request-client-needs-a-client
  "With no client connected the call raises +CLIENT-UNAVAILABLE+."
  (let ((server (make-server :token (token))))
    (handler-case (request-client server "ui/message" nil)
      (jsonrpc-error (condition)
        (is (eql +client-unavailable+ (jsonrpc-error-code condition))))
      (:no-error (&rest values)
        (declare (ignore values))
        (fail "No error was raised.")))))

(test request-client-fails-when-the-client-goes-away
  "A call that waits for a client that closes is answered at once with
+CLIENT-UNAVAILABLE+, not at its timeout."
  (let* ((server (make-server :token (token)))
         (port (start-server server)))
    (unwind-protect
         (multiple-value-bind (socket stream) (connect port)
           (initialize stream (token))
           (sleep 0.2)
           (let* ((start (get-internal-real-time))
                  (thread (in-thread
                           (lambda () (request-client server "ui/input" nil
                                                      :timeout 20)))))
             (read-message stream)
             (socket-close socket)
             (let ((outcome (join-thread thread)))
               (is (eq :error (first outcome)))
               (is (eql +client-unavailable+
                        (jsonrpc-error-code (second outcome))))
               (is (< (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second)
                      10)))))
      (stop-server server))))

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


;;; Indentation

(test config-indentation-lists-the-rules-of-the-user
  "config/indentation returns the rules of the config, with the spec as
JSON."
  (define-in-user "(define-indentation locutus-with (4 &body))")
  (define-in-user "(define-indentation locutus-plain nil)")
  (let* ((server (make-server :token (token)))
         (hub (register-ide-methods server)))
    (register-indentation-methods hub)
    (let ((port (start-server server)))
      (unwind-protect
           (multiple-value-bind (socket stream) (connect port)
             (unwind-protect
                  (progn
                    (initialize stream (token))
                    (let* ((rules (gethash
                                   "rules"
                                   (gethash "result"
                                            (call stream 2
                                                  "config/indentation"))))
                           (with (find "locutus-with" rules
                                       :key (lambda (rule)
                                              (gethash "name" rule))
                                       :test #'string=))
                           (plain (find "locutus-plain" rules
                                        :key (lambda (rule)
                                               (gethash "name" rule))
                                        :test #'string=)))
                      (is (equalp #(4 "&body") (gethash "spec" with)))
                      (is (eq 'null (gethash "spec" plain)))))
               (socket-close socket)))
        (stop-server server)))))


;;; Hooks

(defclass locutus-event (event) ()
  (:documentation "An event only the tests of the hooks fire."))

(defclass locutus-quiet-event () ()
  (:documentation "An event no hook wants, not even one on EVENT."))

(defvar *fired* '()
  "What the hooks of the tests have done, last first.")

(test fire-hook-runs-the-hooks-and-isolates-failures
  "The hooks run in order in a thread of their own, and one that fails
does not stop the next."
  (setf *fired* '())
  (define-in-user "(define-hook locutus-one clide/tests/base::locutus-event ()
                     (push :one clide/tests/base::*fired*))")
  (define-in-user "(define-hook locutus-two clide/tests/base::locutus-event ()
                     (error \"boom\"))")
  (define-in-user "(define-hook locutus-three
                       clide/tests/base::locutus-event ()
                     (push :three clide/tests/base::*fired*))")
  (let ((*error-output* (make-broadcast-stream)))
    (join-thread (fire-hook (make-instance 'locutus-event))))
  (is (equal '(:three :one) *fired*))
  (is (null (fire-hook (make-instance 'locutus-quiet-event)))))

(test saved-event-method-fires-save-hooks
  "events/saved fires the save hooks with the path."
  (define-in-user "(define-hook locutus-saved save-event (event)
                     (push (event-path event)
                           clide/tests/base::*fired*))")
  (setf *fired* '())
  (let* ((server (make-server :token (token)))
         (hub (register-ide-methods server)))
    (register-event-methods hub)
    (let ((port (start-server server)))
      (unwind-protect
           (multiple-value-bind (socket stream) (connect port)
             (unwind-protect
                  (progn
                    (initialize stream (token))
                    (call stream 2 "events/saved"
                          (make-object "path" "/home/locutus/a.lisp"))
                    (loop :repeat 100
                          :until *fired*
                          :do (sleep 0.05)))
               (socket-close socket)))
        (stop-server server))))
  (is (equal '("/home/locutus/a.lisp") *fired*)))
