(defpackage :clide/tests/extension/command-methods
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:extension-suite)
  (:import-from :usocket
                #:socket-close)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/base/server
                #:make-server
                #:start-server
                #:stop-server)
  (:import-from :clide/ide
                #:register-ide-methods)
  (:import-from :clide/extension/command-methods
                #:+command-failed+
                #:register-command-methods)
  (:import-from :clide/tests/harness/server
                #:token
                #:connect
                #:call
                #:initialize
                #:error-code
                #:define-in-user)
  (:documentation "The command methods."))

(in-package :clide/tests/extension/command-methods)


;;; Code:

(in-suite extension-suite)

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
