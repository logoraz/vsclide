(defpackage :clide/tests/extension/config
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
  (:import-from :clide/extension/config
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
  (:import-from :clide/extension/commands
                #:find-command)
  (:import-from :clide/reader/forms
                #:find-form
                #:form-role)
  (:import-from :clide/tests/harness/server
                #:token
                #:connect
                #:call
                #:initialize
                #:error-code)
  (:documentation "Loading the config and project files."))

(in-package :clide/tests/extension/config)


;;; Code:

(in-suite extension-suite)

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
