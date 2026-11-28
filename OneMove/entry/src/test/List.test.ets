import localUnitTest from './LocalUnit.test';
import gridNavigationTest from './GridNavigation.test';

export default function testsuite() {
  localUnitTest();
  gridNavigationTest();
}
