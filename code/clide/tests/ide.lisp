(defpackage :clide/tests/ide
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:interface-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:error-code
                #:await-note
                #:with-ide
                #:connect-ide
                #:eval-ide)
  (:documentation "The ide methods."))

(in-package :clide/tests/ide)


;;; Code:

(in-suite interface-suite)

(test ide-needs-a-connection
  "Evaluating before connecting is a not-connected error."
  (with-ide (session slynk-port)
    (is (= -32002 (error-code (rpc session "ide/eval"
                                   (make-object "code" "1")))))))

(test ide-connect-refused
  "Connecting to a port with no server is a slynk failure."
  (with-ide (session slynk-port)
    (is (= -32003 (error-code (rpc session "ide/connect"
                                   (make-object "port" 1)))))))

(test ide-connect-reports-implementation
  "ide/connect returns the implementation type and version."
  (with-ide (session slynk-port)
    (let* ((info (connect-ide session slynk-port))
           (implementation (gethash "implementation" info)))
      (is (string= (lisp-implementation-type)
                   (gethash "type" implementation)))
      (is (string= (lisp-implementation-version)
                   (gethash "version" implementation)))
      (is (integerp (gethash "pid" info)))
      (is (stringp (gethash "name" (gethash "package" info)))))))

(test ide-eval-value
  "ide/eval returns the printed value and no output."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((reply (eval-ide session "(+ 1 2)")))
      (is (eq t (gethash "ok" reply)))
      (is (string= "3" (gethash "value" reply)))
      (is (string= "" (gethash "output" reply))))))

(test ide-eval-output
  "ide/eval returns what the code printed, apart from its value."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((reply (eval-ide session "(progn (princ \"hi\") 42)")))
      (is (string= "hi" (gethash "output" reply)))
      (is (string= "42" (gethash "value" reply))))))

(test ide-eval-error
  "A Lisp error is a normal reply with ok false and the message."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((reply (eval-ide session "(error \"boom ~a\" 7)")))
      (is (eq nil (gethash "ok" reply)))
      (is (search "boom 7" (gethash "error" reply))))
    (is (string= "2" (gethash "value" (eval-ide session "(+ 1 1)"))))))

(test ide-eval-package
  "The package parameter sets *package* for the evaluation."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (search "COMMON-LISP"
                (gethash "value"
                         (eval-ide session "(package-name *package*)"
                                   "COMMON-LISP"))))))

(test ide-eval-unicode
  "Non-ASCII text survives the trip through both protocols."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let* ((text (format nil "caf~c ~c" (code-char #xe9) (code-char #x3bb)))
           (reply (eval-ide session (format nil "(princ ~s)" text))))
      (is (string= text (gethash "output" reply))))))

(test ide-sylvesters
  "ide/sylvesters returns the text of slynk's own sylvesters.txt, or
null when this install has none; it needs a connection."
  (with-ide (session slynk-port)
    (is (= -32002 (error-code (rpc session "ide/sylvesters"))))
    (connect-ide session slynk-port)
    (let ((text (gethash "text" (result (rpc session "ide/sylvesters")))))
      (is (or (eq 'null text)
              (and (stringp text) (search "@@@@" text)))))))

(test ide-disconnect
  "After ide/disconnect, evaluating is a not-connected error."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (is (eq 'null (result (rpc session "ide/disconnect"))))
    (is (= -32002 (error-code (rpc session "ide/eval"
                                   (make-object "code" "1")))))))

(defun connect-named (session slynk-port name)
  "Open a connection called NAME to SLYNK-PORT and return the result."
  (result (rpc session "ide/connect"
               (make-object "port" slynk-port "name" name))))

(defun eval-on (session id code)
  "Send ide/eval for CODE on connection ID and return the reply."
  (rpc session "ide/eval"
       (make-object "code" code "connectionId" id)))

(test ide-connections-are-numbered
  "Each ide/connect opens a new connection with its own id, name, host
and port, and ide/connections lists them in order."
  (with-ide (session slynk-port)
    (let* ((first (connect-named session slynk-port "locutus-one"))
           (second (connect-named session slynk-port "locutus-two"))
           (listed (gethash "connections"
                            (result (rpc session "ide/connections")))))
      (is (/= (gethash "connectionId" first)
              (gethash "connectionId" second)))
      (is (string= "locutus-two" (gethash "name" second)))
      (is (= slynk-port (gethash "port" second)))
      (is (= 2 (length listed)))
      (is (equal (list "locutus-one" "locutus-two")
                 (map 'list (lambda (entry) (gethash "name" entry))
                      listed))))))

(test ide-connections-need-an-id-when-several
  "With several connections open a request must name one; with one it
need not."
  (with-ide (session slynk-port)
    (let ((one (connect-named session slynk-port "locutus-one")))
      (is (string= "3" (gethash "value" (eval-ide session "(+ 1 2)"))))
      (let ((two (connect-named session slynk-port "locutus-two")))
        (is (= -32602 (error-code (rpc session "ide/eval"
                                       (make-object "code" "1")))))
        (is (string= "3"
                     (gethash "value"
                              (result (eval-on
                                       session
                                       (gethash "connectionId" two)
                                       "(+ 1 2)")))))
        (is (string= "3"
                     (gethash "value"
                              (result (eval-on
                                       session
                                       (gethash "connectionId" one)
                                       "(+ 1 2)")))))))))

(test ide-disconnect-leaves-the-others
  "Disconnecting one connection leaves the other working, and the one
closed is not connected."
  (with-ide (session slynk-port)
    (let* ((one (gethash "connectionId"
                         (connect-named session slynk-port "locutus-one")))
           (two (gethash "connectionId"
                         (connect-named session slynk-port "locutus-two"))))
      (is (eq 'null (result (rpc session "ide/disconnect"
                                 (make-object "connectionId" one)))))
      (is (= -32002 (error-code (eval-on session one "1"))))
      (is (string= "2" (gethash "value"
                                (result (eval-on session two "(+ 1 1)")))))
      (is (= 1 (length (gethash "connections"
                                (result (rpc session "ide/connections")))))))))

(test ide-connect-again-replaces-a-connection
  "ide/connect with an open connectionId replaces that connection and
keeps its id."
  (with-ide (session slynk-port)
    (let* ((first (connect-named session slynk-port "locutus-one"))
           (id (gethash "connectionId" first))
           (again (result (rpc session "ide/connect"
                               (make-object "port" slynk-port
                                            "name" "locutus-again"
                                            "connectionId" id)))))
      (is (= id (gethash "connectionId" again)))
      (is (= 1 (length (gethash "connections"
                                (result (rpc session "ide/connections"))))))
      (is (string= "2" (gethash "value"
                                (result (eval-on session id "(+ 1 1)"))))))))

(test ide-notifications-carry-the-connection
  "A REPL's notifications name the connection that sent them."
  (with-ide (session slynk-port)
    (connect-named session slynk-port "locutus-one")
    (let ((two (gethash "connectionId"
                        (connect-named session slynk-port "locutus-two"))))
      (rpc session "ide/repl/create" (make-object "connectionId" two))
      (is (= two (gethash "connectionId"
                          (gethash "params"
                                   (await-note session
                                               "ide/repl/prompt"))))))))
